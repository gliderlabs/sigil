package sigil

import (
	"os"
	"reflect"
	"sort"
	"strings"
	"testing"
)

func setupEnv(t *testing.T) {
	t.Helper()
	original := os.Environ()
	t.Cleanup(func() { restoreEnv(original) })
	restoreEnv([]string{"PATH=/bin", "APP_NAME=sigil", "APP_PORT=80", "SECRET=hunter2"})
}

func envNames() []string {
	var names []string
	for _, kvp := range os.Environ() {
		name, _, _ := strings.Cut(kvp, "=")
		names = append(names, name)
	}
	sort.Strings(names)
	return names
}

func TestAllowEnv(t *testing.T) {
	for _, tt := range []struct {
		patterns []string
		expected []string
	}{
		{[]string{}, []string{"PATH"}},
		{[]string{"APP_NAME"}, []string{"APP_NAME", "PATH"}},
		{[]string{"APP_NAME", "UNSET"}, []string{"APP_NAME", "PATH"}},
		{[]string{"APP"}, []string{"PATH"}},
		{[]string{"app_name"}, []string{"PATH"}},
		{[]string{"APP_*"}, []string{"APP_NAME", "APP_PORT", "PATH"}},
		{[]string{"APP_PORT", "SEC*"}, []string{"APP_PORT", "PATH", "SECRET"}},
		{[]string{"*"}, []string{"APP_NAME", "APP_PORT", "PATH", "SECRET"}},
	} {
		t.Run(strings.Join(tt.patterns, ","), func(t *testing.T) {
			setupEnv(t)
			if err := AllowEnv(tt.patterns); err != nil {
				t.Fatal(err)
			}
			if names := envNames(); !reflect.DeepEqual(names, tt.expected) {
				t.Errorf("expected %v, got %v", tt.expected, names)
			}
		})
	}
}

func TestAllowEnvInvalidPattern(t *testing.T) {
	setupEnv(t)
	before := envNames()
	if err := AllowEnv([]string{"APP_NAME", "APP_["}); err == nil {
		t.Error("expected an invalid pattern to fail")
	}
	if names := envNames(); !reflect.DeepEqual(names, before) {
		t.Errorf("expected the environment to be unchanged, got %v", names)
	}
}

func TestAllowEnvExecute(t *testing.T) {
	setupEnv(t)
	PosixPreprocess = true
	defer func() { PosixPreprocess = false }()
	if err := AllowEnv([]string{"APP_NAME"}); err != nil {
		t.Fatal(err)
	}

	// the second run checks that the first did not restore the removed variables
	for i := 0; i < 2; i++ {
		vars := map[string]interface{}{"name": "Jeff"}
		buf, err := Execute([]byte(`${name},${APP_NAME},${SECRET:-unset}`), vars, "test")
		if err != nil {
			t.Fatal(err)
		}
		if buf.String() != "Jeff,sigil,unset" {
			t.Errorf("expected 'Jeff,sigil,unset', got %q", buf.String())
		}
	}
}
