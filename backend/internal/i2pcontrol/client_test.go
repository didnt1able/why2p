package i2pcontrol

import "testing"

func TestNetStatusText(t *testing.T) {
	if NetStatusText(0) != "OK" {
		t.Fatal(NetStatusText(0))
	}
	if NetStatusText(2) != "Firewalled" {
		t.Fatal(NetStatusText(2))
	}
}
