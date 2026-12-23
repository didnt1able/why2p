package torrents

import (
	"encoding/binary"
	"fmt"
	"io"
	"net"
	"time"
)

const (
	msgChoke         = 0
	msgUnchoke       = 1
	msgInterested    = 2
	msgNotInterested = 3
	msgHave          = 4
	msgBitfield      = 5
	msgRequest       = 6
	msgPiece         = 7
	msgExtended      = 20

	extHandshake = 0
	extMetadata  = 1

	blockSize    = 16 * 1024
	metadataSize = 16 * 1024
	maxMessage   = 1 << 20
)

var protocolName = []byte("BitTorrent protocol")

type handshake struct {
	InfoHash [20]byte
	PeerID   [20]byte
	Extended bool
}

func writeHandshake(conn net.Conn, hash, peerID [20]byte) error {
	var reserved [8]byte
	reserved[5] = 0x10
	buf := make([]byte, 0, 68)
	buf = append(buf, byte(len(protocolName)))
	buf = append(buf, protocolName...)
	buf = append(buf, reserved[:]...)
	buf = append(buf, hash[:]...)
	buf = append(buf, peerID[:]...)
	_ = conn.SetDeadline(time.Now().Add(20 * time.Second))
	_, err := conn.Write(buf)
	return err
}

func readHandshake(conn net.Conn) (handshake, error) {
	_ = conn.SetDeadline(time.Now().Add(20 * time.Second))
	var hdr [1]byte
	if _, err := io.ReadFull(conn, hdr[:]); err != nil {
		return handshake{}, err
	}
	if int(hdr[0]) != len(protocolName) {
		return handshake{}, fmt.Errorf("unexpected peer protocol")
	}
	rest := make([]byte, int(hdr[0])+48)
	if _, err := io.ReadFull(conn, rest); err != nil {
		return handshake{}, err
	}
	if string(rest[:len(protocolName)]) != string(protocolName) {
		return handshake{}, fmt.Errorf("unexpected peer protocol")
	}
	var hs handshake
	reserved := rest[len(protocolName) : len(protocolName)+8]
	hs.Extended = reserved[5]&0x10 != 0
	copy(hs.InfoHash[:], rest[len(protocolName)+8:len(protocolName)+28])
	copy(hs.PeerID[:], rest[len(protocolName)+28:])
	return hs, nil
}

func writeMessage(conn net.Conn, id byte, payload []byte) error {
	buf := make([]byte, 5+len(payload))
	binary.BigEndian.PutUint32(buf[:4], uint32(1+len(payload)))
	buf[4] = id
	copy(buf[5:], payload)
	_ = conn.SetDeadline(time.Now().Add(30 * time.Second))
	_, err := conn.Write(buf)
	return err
}

func writeKeepalive(conn net.Conn) error {
	_ = conn.SetDeadline(time.Now().Add(30 * time.Second))
	_, err := conn.Write([]byte{0, 0, 0, 0})
	return err
}

func readMessage(conn net.Conn) (id byte, payload []byte, keepalive bool, err error) {
	_ = conn.SetDeadline(time.Now().Add(90 * time.Second))
	var hdr [4]byte
	if _, err := io.ReadFull(conn, hdr[:]); err != nil {
		return 0, nil, false, err
	}
	n := binary.BigEndian.Uint32(hdr[:])
	if n == 0 {
		return 0, nil, true, nil
	}
	if n > maxMessage {
		return 0, nil, false, fmt.Errorf("peer message too large")
	}
	buf := make([]byte, n)
	if _, err := io.ReadFull(conn, buf); err != nil {
		return 0, nil, false, err
	}
	return buf[0], buf[1:], false, nil
}

func writeHave(conn net.Conn, index int) error {
	var payload [4]byte
	binary.BigEndian.PutUint32(payload[:], uint32(index))
	return writeMessage(conn, msgHave, payload[:])
}

func writeBitfield(conn net.Conn, have []bool) error {
	if len(have) == 0 {
		return nil
	}
	bits := make([]byte, (len(have)+7)/8)
	any := false
	for i, ok := range have {
		if ok {
			bits[i/8] |= 1 << (7 - uint(i%8))
			any = true
		}
	}
	if !any {
		return nil
	}
	return writeMessage(conn, msgBitfield, bits)
}

func parseBitfield(payload []byte, pieces int) []bool {
	have := make([]bool, pieces)
	for i := 0; i < pieces; i++ {
		if i/8 < len(payload) && payload[i/8]&(1<<(7-uint(i%8))) != 0 {
			have[i] = true
		}
	}
	return have
}

func writeRequest(conn net.Conn, index, begin, length int) error {
	var payload [12]byte
	binary.BigEndian.PutUint32(payload[0:4], uint32(index))
	binary.BigEndian.PutUint32(payload[4:8], uint32(begin))
	binary.BigEndian.PutUint32(payload[8:12], uint32(length))
	return writeMessage(conn, msgRequest, payload[:])
}

func parseRequest(payload []byte) (index, begin, length int, err error) {
	if len(payload) != 12 {
		return 0, 0, 0, fmt.Errorf("bad request")
	}
	index = int(binary.BigEndian.Uint32(payload[0:4]))
	begin = int(binary.BigEndian.Uint32(payload[4:8]))
	length = int(binary.BigEndian.Uint32(payload[8:12]))
	if length <= 0 || length > blockSize {
		return 0, 0, 0, fmt.Errorf("bad request length")
	}
	return index, begin, length, nil
}

func writePiece(conn net.Conn, index, begin int, block []byte) error {
	payload := make([]byte, 8+len(block))
	binary.BigEndian.PutUint32(payload[0:4], uint32(index))
	binary.BigEndian.PutUint32(payload[4:8], uint32(begin))
	copy(payload[8:], block)
	return writeMessage(conn, msgPiece, payload)
}

func parsePiece(payload []byte) (index, begin int, block []byte, err error) {
	if len(payload) < 8 {
		return 0, 0, nil, fmt.Errorf("bad piece")
	}
	index = int(binary.BigEndian.Uint32(payload[0:4]))
	begin = int(binary.BigEndian.Uint32(payload[4:8]))
	return index, begin, payload[8:], nil
}

func writeExtended(conn net.Conn, extID byte, payload []byte) error {
	buf := make([]byte, 1+len(payload))
	buf[0] = extID
	copy(buf[1:], payload)
	return writeMessage(conn, msgExtended, buf)
}

func writeExtHandshake(conn net.Conn, metadataLen int) error {
	dict := map[string]any{
		"m": map[string]any{"ut_metadata": int64(extMetadata)},
	}
	if metadataLen > 0 {
		dict["metadata_size"] = int64(metadataLen)
	}
	raw, err := Marshal(dict)
	if err != nil {
		return err
	}
	return writeExtended(conn, extHandshake, raw)
}

func parseExtHandshake(payload []byte) (metaID int, metadataLen int, err error) {
	v, err := Unmarshal(payload)
	if err != nil {
		return 0, 0, err
	}
	root, ok := v.(map[string]any)
	if !ok {
		return 0, 0, fmt.Errorf("bad extension handshake")
	}
	if m, ok := root["m"].(map[string]any); ok {
		metaID = int(asInt(m["ut_metadata"]))
	}
	metadataLen = int(asInt(root["metadata_size"]))
	return metaID, metadataLen, nil
}

func writeMetadataRequest(conn net.Conn, peerMetaID, piece int) error {
	raw, err := Marshal(map[string]any{"msg_type": int64(0), "piece": int64(piece)})
	if err != nil {
		return err
	}
	return writeExtended(conn, byte(peerMetaID), raw)
}

func parseMetadataMessage(payload []byte) (msgType, piece, total int, data []byte, err error) {
	v, n, err := readValue(payload, 0)
	if err != nil {
		return 0, 0, 0, nil, err
	}
	root, ok := v.(map[string]any)
	if !ok {
		return 0, 0, 0, nil, fmt.Errorf("bad metadata message")
	}
	msgType = int(asInt(root["msg_type"]))
	piece = int(asInt(root["piece"]))
	total = int(asInt(root["total_size"]))
	if n < len(payload) {
		data = payload[n:]
	}
	return msgType, piece, total, data, nil
}

func writeMetadataData(conn net.Conn, piece, total int, data []byte) error {
	raw, err := Marshal(map[string]any{
		"msg_type":   int64(1),
		"piece":      int64(piece),
		"total_size": int64(total),
	})
	if err != nil {
		return err
	}
	return writeExtended(conn, extMetadata, append(raw, data...))
}
