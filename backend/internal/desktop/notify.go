package desktop

import (
	"os/exec"
	"strings"
)

// Notify sends a desktop notification and never fails the caller.
func Notify(title, body string) {
	title = strings.TrimSpace(title)
	body = strings.TrimSpace(body)
	if title == "" {
		return
	}
	if err := exec.Command("gdbus", "call", "--session",
		"--dest", "org.freedesktop.Notifications",
		"--object-path", "/org/freedesktop/Notifications",
		"--method", "org.freedesktop.Notifications.Notify",
		"I2P Desktop", "0", "i2pd-desktop", title, body, "[]", "{}", "4000",
	).Run(); err == nil {
		return
	}
	_ = exec.Command("notify-send", "--app-name=I2P Desktop", title, body).Run()
}
