package proxy

import (
	"strings"
	"testing"
)

func TestPACRoutesI2P(t *testing.T) {
	pac := PAC(4444)
	if !strings.Contains(pac, ".i2p") || !strings.Contains(pac, "127.0.0.1:4444") {
		t.Fatalf("pac = %s", pac)
	}
}
