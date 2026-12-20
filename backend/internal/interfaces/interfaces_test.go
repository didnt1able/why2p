package interfaces

import "testing"

func TestListIncludesLoopback(t *testing.T) {
	list, err := List()
	if err != nil {
		t.Fatal(err)
	}
	if len(list) == 0 {
		t.Fatal("expected at least one interface")
	}
	found := false
	for _, iface := range list {
		if iface.Loopback {
			found = true
			if !iface.Up {
				t.Fatalf("loopback should be up: %+v", iface)
			}
		}
	}
	if !found {
		t.Fatal("loopback interface missing")
	}
}
