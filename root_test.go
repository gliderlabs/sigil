package sigil

import (
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"text/template"
)

func setupRoot(t *testing.T) string {
	t.Helper()
	base := t.TempDir()
	root := filepath.Join(base, "root")
	if err := os.MkdirAll(filepath.Join(root, "sub"), 0755); err != nil {
		t.Fatal(err)
	}
	for path, content := range map[string]string{
		"outside.txt":         "outside",
		"root/file.txt":       "file",
		"root/sub/nested.txt": "nested",
	} {
		if err := os.WriteFile(filepath.Join(base, path), []byte(content), 0644); err != nil {
			t.Fatal(err)
		}
	}
	if err := SetRoot(root); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		templateRoot.Close()
		templateRoot = nil
		TemplatePath = nil
	})
	return root
}

func TestRootReadsFiles(t *testing.T) {
	setupRoot(t)
	for file, expected := range map[string]string{
		"file.txt":                 "file",
		"./file.txt":               "file",
		"sub/nested.txt":           "nested",
		"sub/../file.txt":          "file",
		"sub/./../sub/../file.txt": "file",
	} {
		path, err := LookPath(file)
		if err != nil {
			t.Errorf("%s: %v", file, err)
			continue
		}
		data, err := ReadFile(path)
		if err != nil {
			t.Errorf("%s: %v", file, err)
		}
		if string(data) != expected {
			t.Errorf("%s: expected %q, got %q", file, expected, data)
		}
	}
}

func TestRootUsesIncludingDirectory(t *testing.T) {
	setupRoot(t)
	PushPath("sub")
	defer PopPath()
	for file, expected := range map[string]string{
		"nested.txt":  "sub/nested.txt",
		"../file.txt": "file.txt",
	} {
		path, err := LookPath(file)
		if err != nil || path != expected {
			t.Errorf("%s: expected %q, got %q, %v", file, expected, path, err)
		}
	}
}

func TestRootRejectsPathsOutside(t *testing.T) {
	root := setupRoot(t)
	for _, file := range []string{
		"../outside.txt",
		"sub/../../outside.txt",
		filepath.Join(root, "file.txt"),
		"/etc/passwd",
	} {
		if _, err := LookPath(file); err == nil {
			t.Errorf("%s: expected LookPath to fail", file)
		}
		if _, err := Exists(file); err == nil {
			t.Errorf("%s: expected Exists to fail", file)
		}
		if _, err := ReadDir(file); err == nil {
			t.Errorf("%s: expected ReadDir to fail", file)
		}
	}
}

func TestRootRejectsSymlinks(t *testing.T) {
	root := setupRoot(t)
	for link, target := range map[string]string{
		"inside-file":  "file.txt",
		"outside-file": "../outside.txt",
		"inside-dir":   "sub",
		"outside-dir":  "..",
		"missing":      "does-not-exist",
	} {
		if err := os.Symlink(target, filepath.Join(root, link)); err != nil {
			t.Fatal(err)
		}
	}
	for _, file := range []string{
		"inside-file",
		"outside-file",
		"inside-dir",
		"inside-dir/nested.txt",
		"outside-dir/outside.txt",
		"missing",
		".",
	} {
		_, err := ReadDir(file)
		if err == nil || !strings.Contains(err.Error(), "symlinks are not allowed") {
			t.Errorf("%s: expected a symlink error from ReadDir, got %v", file, err)
		}
		if file == "." {
			continue
		}
		_, err = Exists(file)
		if err == nil || !strings.Contains(err.Error(), "symlinks are not allowed") {
			t.Errorf("%s: expected a symlink error from Exists, got %v", file, err)
		}
	}
}

func TestRootRejectsNamedPipes(t *testing.T) {
	root := setupRoot(t)
	if err := syscall.Mkfifo(filepath.Join(root, "pipe"), 0644); err != nil {
		t.Fatal(err)
	}
	if _, err := ReadFile("pipe"); err == nil {
		t.Error("expected reading a named pipe to fail")
	}
}

func TestRootMissingFiles(t *testing.T) {
	setupRoot(t)
	for _, file := range []string{"missing.txt", "missing/file.txt", "file.txt/child"} {
		exists, err := Exists(file)
		if exists || err != nil {
			t.Errorf("%s: expected false, got %v, %v", file, exists, err)
		}
	}
}

func TestSetRootMissingDirectory(t *testing.T) {
	for _, dir := range []string{"", "/does/not/exist"} {
		if err := SetRoot(dir); err == nil {
			t.Errorf("%q: expected an error", dir)
		}
	}
}

func TestAllowFunctions(t *testing.T) {
	original := fnMap
	defer func() { fnMap = original }()
	fnMap = template.FuncMap{
		"one": func() string { return "1" },
		"two": func() string { return "2" },
	}

	if err := AllowFunctions([]string{"one", "unknown"}); err == nil {
		t.Error("expected an unknown function to fail")
	}
	if err := AllowFunctions([]string{"one"}); err != nil {
		t.Fatal(err)
	}

	buf, err := Execute([]byte(`{{ one }}{{ printf "%s" "x" }}`), map[string]interface{}{}, "test")
	if err != nil || buf.String() != "1x" {
		t.Errorf("expected '1x', got %q, %v", buf.String(), err)
	}
	_, err = Execute([]byte(`{{ two }}`), map[string]interface{}{}, "test")
	if err == nil || !strings.Contains(err.Error(), `function "two" not defined`) {
		t.Errorf("expected an undefined function error, got %v", err)
	}
}
