package sigil

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"text/template"

	"github.com/joho/godotenv"
	"github.com/mgood/go-posix"
	"gopkg.in/yaml.v2"
)

var (
	TemplatePath    []string
	PosixPreprocess bool
)

var leftDelim = "{{"
var rightDelim = "}}"
var fnMap = template.FuncMap{}

func init() {
	delims := os.Getenv("SIGIL_DELIMS")
	if delims != "" {
		d := strings.Split(delims, ",")
		leftDelim = d[0]
		rightDelim = d[1]
	}
}

type NamedReader struct {
	io.Reader
	Name string
}

type opaqueReader struct {
	reader io.Reader
}

func (r opaqueReader) Read(p []byte) (int, error) {
	return r.reader.Read(p)
}

// NewNamedReader returns a NamedReader that only exposes the Read method of the reader to templates
func NewNamedReader(reader io.Reader, name string) NamedReader {
	return NamedReader{Reader: opaqueReader{reader: reader}, Name: name}
}

func String(in interface{}) (string, string, bool) {
	switch obj := in.(type) {
	case string:
		return obj, "", true
	case NamedReader:
		data, err := io.ReadAll(obj)
		if err != nil {
			// TODO: better overall error/panic handling
			panic(err)
		}
		return string(data), obj.Name, true
	case fmt.Stringer:
		return obj.String(), "", true
	default:
		return "", "", false
	}
}

func Register(fm template.FuncMap) {
	for k, v := range fm {
		fnMap[k] = v
	}
}

// AllowFunctions removes every registered function that is not named. Functions built into
// text/template are always available.
func AllowFunctions(names []string) error {
	allowed := template.FuncMap{}
	for _, name := range names {
		fn, ok := fnMap[name]
		if !ok {
			return fmt.Errorf("unknown function: %q", name)
		}
		allowed[name] = fn
	}
	fnMap = allowed
	return nil
}

func PushPath(path string) {
	TemplatePath = append([]string{path}, TemplatePath...)
}

func PopPath() {
	_, TemplatePath = TemplatePath[0], TemplatePath[1:]
}

func LookPath(file string) (string, error) {
	if templateRoot != nil {
		return lookRootPath(file)
	}
	if strings.HasPrefix(file, "/") {
		if fileExists(file) {
			return file, nil
		}
	} else {
		cwd, _ := os.Getwd()
		search := append([]string{cwd}, TemplatePath...)
		for _, path := range search {
			filepath := filepath.Join(path, file)
			if fileExists(filepath) {
				return filepath, nil
			}
		}
	}
	return "", fmt.Errorf("Not found in path: %s %v", file, TemplatePath)
}

func fileExists(path string) bool {
	if _, err := os.Stat(path); os.IsNotExist(err) {
		return false
	}
	return true
}

func convertYAMLValue(v interface{}) interface{} {
	switch t := v.(type) {
	case map[interface{}]interface{}:
		return convertYAMLMap(t)
	case []interface{}:
		for i, elem := range t {
			t[i] = convertYAMLValue(elem)
		}
		return t
	default:
		return v
	}
}

func convertYAMLMap(m map[interface{}]interface{}) map[string]interface{} {
	result := make(map[string]interface{})
	for k, v := range m {
		result[fmt.Sprintf("%v", k)] = convertYAMLValue(v)
	}
	return result
}

func parseEnvContent(data []byte) (map[string]interface{}, error) {
	parsed, err := godotenv.Parse(bytes.NewReader(data))
	if err != nil {
		return nil, err
	}
	vars := make(map[string]interface{}, len(parsed))
	for k, v := range parsed {
		vars[k] = v
	}
	return vars, nil
}

// ParseVarsFile reads a file and parses it as template variables.
// The format is auto-detected by file extension:
// .json files are parsed as JSON objects, .yaml/.yml as YAML mappings,
// and all other extensions as key=value lines.
func ParseVarsFile(path string) (map[string]interface{}, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("failed to read vars file %s: %w", path, err)
	}

	ext := strings.ToLower(filepath.Ext(path))
	switch ext {
	case ".json":
		var obj map[string]interface{}
		if err := json.Unmarshal(data, &obj); err != nil {
			return nil, fmt.Errorf("failed to parse JSON vars file %s: %w", path, err)
		}
		return obj, nil
	case ".yaml", ".yml":
		var obj interface{}
		if err := yaml.Unmarshal(data, &obj); err != nil {
			return nil, fmt.Errorf("failed to parse YAML vars file %s: %w", path, err)
		}
		if obj == nil {
			return make(map[string]interface{}), nil
		}
		m, ok := obj.(map[interface{}]interface{})
		if !ok {
			return nil, fmt.Errorf("YAML vars file %s must contain a mapping at top level", path)
		}
		return convertYAMLMap(m), nil
	default:
		return parseEnvContent(data)
	}
}

func restoreEnv(env []string) {
	os.Clearenv()
	for _, kvp := range env {
		kv := strings.SplitN(kvp, "=", 2)
		os.Setenv(kv[0], kv[1])
	}
}

var templateVarRe = regexp.MustCompile(`\$([a-zA-Z_][a-zA-Z0-9_]*)`)

func Execute(input []byte, vars map[string]interface{}, name string) (bytes.Buffer, error) {
	var tmplVars string
	var err error
	defer restoreEnv(os.Environ())
	// Scan template for $variable references and declare missing ones as nil.
	// This allows patterns like {{ $x | default "foo" }} to work when x is not provided.
	for _, match := range templateVarRe.FindAllSubmatch(input, -1) {
		varName := string(match[1])
		if _, exists := vars[varName]; !exists {
			vars[varName] = nil
		}
	}
	for k, iv := range vars {
		if v, ok := iv.(string); ok {
			err := os.Setenv(k, v)
			if err != nil {
				return bytes.Buffer{}, err
			}
		}
		tmplVars = tmplVars + fmt.Sprintf("%s $%s := .%s %s", leftDelim, k, k, rightDelim)
	}
	inputStr := string(input)
	if PosixPreprocess {
		inputStr, err = posix.ExpandEnv(inputStr)
		if err != nil {
			return bytes.Buffer{}, err
		}
	}

	inputStr = strings.Replace(
		inputStr,
		fmt.Sprintf("\\%s\n%s", rightDelim, leftDelim),
		fmt.Sprintf("%s%s", rightDelim, leftDelim),
		-1,
	)
	tmpl, err := template.New(name).Funcs(fnMap).Delims(leftDelim, rightDelim).Parse(tmplVars + inputStr)
	if err != nil {
		return bytes.Buffer{}, err
	}
	var buf bytes.Buffer
	err = tmpl.Execute(&buf, vars)
	if err != nil {
		return bytes.Buffer{}, err
	}
	return buf, nil
}
