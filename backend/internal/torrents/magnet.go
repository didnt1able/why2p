package torrents

import (
	"net/url"
	"strings"
)

// BuildMagnetURI builds an I2P magnet link from the torrent infohash, name, and trackers.
func BuildMagnetURI(infoHash, name string, trackers []string) string {
	infoHash = strings.ToLower(strings.TrimSpace(infoHash))
	if infoHash == "" {
		return ""
	}
	q := url.Values{}
	q.Set("xt", "urn:btih:"+infoHash)
	if strings.TrimSpace(name) != "" {
		q.Set("dn", name)
	}
	for _, tracker := range trackers {
		tracker = strings.TrimSpace(tracker)
		if tracker == "" {
			continue
		}
		q.Add("tr", tracker)
	}
	return "magnet:?" + q.Encode()
}

func (it *item) magnetURI() string {
	trackers := it.Trackers
	if len(trackers) == 0 && it.Tracker != "" {
		trackers = []string{it.Tracker}
	}
	if uri := BuildMagnetURI(it.InfoHash, it.Name, trackers); uri != "" {
		return uri
	}
	return it.Magnet
}

func (it *item) metainfoAvailable() bool {
	return strings.TrimSpace(it.TorrentFile) != ""
}
