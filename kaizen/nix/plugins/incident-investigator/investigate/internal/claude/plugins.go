package claude

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
)

// InstalledPlugin is the directory the Claude Code profile in configDir installed plugin id (name@marketplace) to.
func InstalledPlugin(configDir, id string) (string, error) {
	path := filepath.Join(configDir, "plugins", "installed_plugins.json")
	data, err := os.ReadFile(path)
	if err != nil {
		return "", fmt.Errorf("plugin %s: %v", id, err)
	}
	var file struct {
		Plugins map[string][]struct {
			InstallPath string `json:"installPath"`
		} `json:"plugins"`
	}
	if err := json.Unmarshal(data, &file); err != nil {
		return "", fmt.Errorf("plugin %s: parse %s: %v", id, path, err)
	}
	for _, install := range file.Plugins[id] {
		if install.InstallPath != "" {
			return install.InstallPath, nil
		}
	}
	return "", fmt.Errorf("plugin %s is not installed in %s", id, configDir)
}
