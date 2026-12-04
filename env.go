package sigil

import (
	"fmt"
	"net/http"
	"net/url"
	"os"
	"path"
	"strings"
)

// AllowEnv removes every environment variable that does not match a name or glob pattern.
// PATH is always available.
func AllowEnv(patterns []string) error {
	for _, pattern := range patterns {
		if _, err := path.Match(pattern, ""); err != nil {
			return fmt.Errorf("invalid environment variable pattern %q: %w", pattern, err)
		}
	}

	// net/http reads the proxy variables once, so this keeps them working after they are removed
	if _, err := http.ProxyFromEnvironment(&http.Request{URL: &url.URL{}}); err != nil {
		return err
	}

	for _, kvp := range os.Environ() {
		name, _, _ := strings.Cut(kvp, "=")
		if name == "PATH" || matchesAny(patterns, name) {
			continue
		}
		if err := os.Unsetenv(name); err != nil {
			return fmt.Errorf("failed to remove environment variable %q: %w", name, err)
		}
	}
	return nil
}

func matchesAny(patterns []string, name string) bool {
	for _, pattern := range patterns {
		if matched, _ := path.Match(pattern, name); matched {
			return true
		}
	}
	return false
}
