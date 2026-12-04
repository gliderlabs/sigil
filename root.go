package sigil

import (
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"syscall"
)

var templateRoot *os.Root

// SetRoot limits template functions to files within a directory. Absolute paths, paths
// outside of the directory and symlinks are errors. It clears TemplatePath.
func SetRoot(dir string) error {
	root, err := os.OpenRoot(dir)
	if err != nil {
		return fmt.Errorf("failed to open root %q: %w", dir, err)
	}
	if templateRoot != nil {
		templateRoot.Close()
	}
	templateRoot = root
	TemplatePath = nil
	return nil
}

// Exists returns whether a file can be found by LookPath
func Exists(file string) (bool, error) {
	_, err := LookPath(file)
	if err == nil {
		return true, nil
	}
	if templateRoot == nil || errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	return false, err
}

// ReadFile reads a path returned by LookPath
func ReadFile(path string) ([]byte, error) {
	if templateRoot == nil {
		return os.ReadFile(path)
	}

	// opening a named pipe blocks unless it is opened in non-blocking mode
	f, err := templateRoot.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return nil, err
	}
	defer f.Close()

	info, err := f.Stat()
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() {
		return nil, fmt.Errorf("not a regular file: %s", path)
	}
	return io.ReadAll(f)
}

// ReadDir lists a directory, sorted by name
func ReadDir(dir string) ([]fs.DirEntry, error) {
	if templateRoot == nil {
		return os.ReadDir(dir)
	}

	path, err := lookRootPath(dir)
	if err != nil {
		return nil, err
	}
	entries, err := fs.ReadDir(templateRoot.FS(), filepath.ToSlash(path))
	if err != nil {
		return nil, err
	}
	for _, entry := range entries {
		if entry.Type()&fs.ModeSymlink != 0 {
			return nil, fmt.Errorf("symlinks are not allowed: %s", filepath.Join(path, entry.Name()))
		}
	}
	return entries, nil
}

// lookRootPath finds a file in the root directory, then in the directories of the including
// templates, and returns its path relative to the root directory
func lookRootPath(file string) (string, error) {
	if filepath.IsAbs(file) {
		return "", fmt.Errorf("path must be relative to the root directory: %s", file)
	}

	outside := false
	for _, dir := range append([]string{"."}, TemplatePath...) {
		path := filepath.Join(dir, file)
		if !filepath.IsLocal(path) {
			outside = true
			continue
		}
		found, err := existsInRoot(path)
		if err != nil {
			return "", err
		}
		if found {
			return path, nil
		}
	}

	if outside {
		return "", fmt.Errorf("path is outside of the root directory: %s", file)
	}
	return "", fmt.Errorf("Not found in root directory: %s: %w", file, fs.ErrNotExist)
}

// existsInRoot returns whether a path exists, and an error if any part of it is a symlink
func existsInRoot(path string) (bool, error) {
	parts := strings.Split(path, string(filepath.Separator))
	for i := range parts {
		current := filepath.Join(parts[:i+1]...)
		info, err := templateRoot.Lstat(current)
		if errors.Is(err, fs.ErrNotExist) {
			return false, nil
		}
		if err != nil {
			return false, err
		}
		if info.Mode()&fs.ModeSymlink != 0 {
			return false, fmt.Errorf("symlinks are not allowed: %s", current)
		}
		if i < len(parts)-1 && !info.IsDir() {
			return false, nil
		}
	}
	return true, nil
}
