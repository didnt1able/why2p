package webtunnels

import (
	"strings"
	"testing"

	"i2pd-desktop/backend/internal/tunnels"
)

const sampleTunnels = `
<b>Inbound tunnels:</b><br>
<div class="list">
<div class="listitem">&#8658; abcd <small style="color:gray"> X</small> &#8658; efgh <small style="color:gray"> N</small> &#8658; 4102:me<span class="tunnel established"> established</span>, 1.25 KiB
</div>
<div class="listitem">&#8658; wxyz &#8658; 2201:me<span class="tunnel building"> building</span>, 0.00 KiB
</div>
</div>
<b>Outbound tunnels:</b><br>
<div class="list">
<div class="listitem">8821:me &#8658; ijkl <small style="color:gray"> O</small> &#8658; mnop <small style="color:gray"> P</small> &#8658;<span class="tunnel expiring"> expiring</span>, 4.00 KiB
</div>
</div>
`

const sampleTransit = `
<table>
<tr><th>=></th><th>ID</th><th>=></th><th>Amount</th><th>Next</th></tr>
<tr class="tcell_center"><td>&#8658;</td><td class="tcell_right">77</td><td>&#8658;</td><td class="tcell_right">512 B</td><td class="tcell_left">&nbsp;qrst</td></tr>
</table>
`

func TestParseRealTunnelPages(t *testing.T) {
	list := ParseTunnels(sampleTunnels)
	if len(list) != 3 {
		t.Fatalf("tunnels = %+v", list)
	}
	in := list[0]
	if in.Direction != "inbound" || in.ID != "4102" || in.State != "established" || in.Bytes != "1.25 KiB" {
		t.Fatalf("inbound = %+v", in)
	}
	if len(in.Hops) != 3 || in.Hops[0].Label != "abcd" || in.Hops[0].Role != "gateway" || in.Hops[2].Label != "You" {
		t.Fatalf("inbound hops = %+v", in.Hops)
	}
	if list[1].State != "building" || list[1].Hops[0].Label != "wxyz" {
		t.Fatalf("building = %+v", list[1])
	}
	out := list[2]
	if out.Direction != "outbound" || out.ID != "8821" || out.State != "expiring" {
		t.Fatalf("outbound = %+v", out)
	}
	if out.Hops[0].Label != "You" || out.Hops[1].Label != "ijkl" || out.Hops[2].Role != "endpoint" || out.Hops[2].Label != "mnop" {
		t.Fatalf("outbound hops = %+v", out.Hops)
	}
	transit := ParseTransit(sampleTransit)
	if len(transit) != 1 || transit[0].ID != "77" || transit[0].Direction != "transit" {
		t.Fatalf("transit = %+v", transit)
	}
	if transit[0].Hops[1].Label != "You" || !strings.Contains(transit[0].Hops[2].Label, "qrst") && transit[0].Hops[2].Label != "qrst" {
		t.Fatalf("transit hops = %+v", transit[0].Hops)
	}
}

func TestFallbackDoesNotInventHashes(t *testing.T) {
	snap := Fallback([]tunnels.Tunnel{{
		Name: "irc", Type: "client", Port: "6668", Destination: "irc.i2p", InboundLength: "3",
	}})
	if snap.Source != "config" || len(snap.Tunnels) != 1 {
		t.Fatalf("%+v", snap)
	}
	for _, hop := range snap.Tunnels[0].Hops {
		if len(hop.Label) == 4 && hop.Label != "You" && hop.Role == "participant" {
			t.Fatalf("invented hash %q", hop.Label)
		}
	}
	if snap.Tunnels[0].Hops[0].Label != "You" || snap.Tunnels[0].Hops[len(snap.Tunnels[0].Hops)-1].Label != "Endpoint" {
		t.Fatalf("hops = %+v", snap.Tunnels[0].Hops)
	}
}
