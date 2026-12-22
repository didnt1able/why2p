package torrents

import (
	"context"
	"encoding/hex"
	"net/url"
	"os"
	"testing"
	"time"
)

func TestLiveTrackerAnnounce(t *testing.T) {
	if os.Getenv("I2P_LIVE_SAM") == "" {
		t.Skip("live tracker check is optional")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	sess, err := OpenSession(ctx, "127.0.0.1:17656", "")
	if err != nil {
		t.Fatal(err)
	}
	defer sess.Close()
	t.Logf("destination length %d private length %d", len(sess.Destination()), len(sess.PrivateDestination()))
	hash, _ := hex.DecodeString("440bff6b2f4faedf9b3aef9a8392109169be3294")
	q := url.Values{}
	q.Set("info_hash", string(hash))
	q.Set("peer_id", "-ID1000-livecheck01")
	q.Set("port", "6881")
	q.Set("uploaded", "0")
	q.Set("downloaded", "0")
	q.Set("left", "1")
	q.Set("compact", "0")
	q.Set("event", "started")
	q.Set("numwant", "20")
	q.Set("ip", sess.Destination()+".i2p")
	peers, err := Announce(ctx, "http://127.0.0.1:14444", "http://tracker2.postman.i2p/announce.php", q)
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("tracker returned %d I2P peers", len(peers))
	for _, peer := range peers {
		if err := ValidatePeer(peer); err != nil {
			t.Fatalf("peer %s: %v", peer, err)
		}
	}
}
