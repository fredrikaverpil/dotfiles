package claude

import (
	"os"
	"path/filepath"
	"testing"

	"gotest.tools/v3/assert"
)

func TestInstalledPlugin(t *testing.T) {
	for _, tt := range []struct {
		name    string
		file    string
		id      string
		want    string
		wantErr string
	}{
		{
			name: "installed",
			file: `{"version": 2, "plugins": {"a@m": [{"scope": "user", "installPath": "/cache/m/a/1.0"}]}}`,
			id:   "a@m",
			want: "/cache/m/a/1.0",
		},
		{
			name:    "not installed",
			file:    `{"version": 2, "plugins": {"a@m": [{"installPath": "/cache/m/a/1.0"}]}}`,
			id:      "b@m",
			wantErr: "plugin b@m is not installed",
		},
		{
			name:    "no plugins file",
			id:      "a@m",
			wantErr: "installed_plugins.json",
		},
		{
			name:    "invalid plugins file",
			file:    `{`,
			id:      "a@m",
			wantErr: "parse",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			dir := t.TempDir()
			if tt.file != "" {
				assert.NilError(t, os.Mkdir(filepath.Join(dir, "plugins"), 0o700))
				assert.NilError(t, os.WriteFile(filepath.Join(dir, "plugins", "installed_plugins.json"), []byte(tt.file), 0o600))
			}

			got, err := InstalledPlugin(dir, tt.id)

			if tt.wantErr != "" {
				assert.ErrorContains(t, err, tt.wantErr)
			} else {
				assert.NilError(t, err)
			}
			assert.Equal(t, got, tt.want)
		})
	}
}
