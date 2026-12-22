package natpmp

import (
	"context"
	"net"
	"sync"
	"time"
)

// Status is the live NAT-PMP card.
type Status struct {
	Enabled    bool      `json:"enabled"`
	Running    bool      `json:"running"`
	Gateway    string    `json:"gateway"`
	LocalIP    string    `json:"localIp"`
	ExternalIP string    `json:"externalIp"`
	TCPPort    int       `json:"tcpPort"`
	UDPPort    int       `json:"udpPort"`
	LastSync   time.Time `json:"lastSync"`
	Error      string    `json:"error"`
}

// Runner renews a mapping until it is turned off.
type Runner struct {
	mu       sync.Mutex
	cancel   context.CancelFunc
	status   Status
	interval time.Duration
	lifetime uint32
	syncFn   func(ctx context.Context, gateway, local string, internal uint16) (Mapping, error)
	apply    func(Mapping) (bool, error)
	refresh  func() (gateway, local string, internal uint16)
	kick     chan struct{}
}

func NewRunner(syncFn func(ctx context.Context, gateway, local string, internal uint16) (Mapping, error), apply func(Mapping) (bool, error)) *Runner {
	return &Runner{
		interval: RenewEvery,
		lifetime: DefaultLifetime,
		syncFn:   syncFn,
		apply:    apply,
		kick:     make(chan struct{}, 1),
	}
}

func (r *Runner) SetInterval(d time.Duration) {
	if d > 0 {
		r.interval = d
	}
}

// SetRefresh re-reads the gateway, bind address, and router port before each renewal.
func (r *Runner) SetRefresh(fn func() (gateway, local string, internal uint16)) {
	r.mu.Lock()
	r.refresh = fn
	r.mu.Unlock()
}

func (r *Runner) Status() Status {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.status
}

// Configure starts or stops the renewal loop. Turning it off cancels the loop immediately.
func (r *Runner) Configure(enabled bool, gateway, local string, internal uint16) {
	r.mu.Lock()
	if r.cancel != nil {
		r.cancel()
		r.cancel = nil
	}
	r.status.Enabled = enabled
	r.status.Running = false
	if !enabled {
		r.status.Error = ""
		r.mu.Unlock()
		return
	}
	ctx, cancel := context.WithCancel(context.Background())
	r.cancel = cancel
	r.status.Running = true
	r.status.Gateway = gateway
	r.status.LocalIP = local
	r.mu.Unlock()
	go r.loop(ctx, gateway, local, internal)
}

// SyncOnce runs one mapping on the caller goroutine.
func (r *Runner) SyncOnce(ctx context.Context, gateway, local string, internal uint16) (Status, error) {
	r.mu.Lock()
	on := r.status.Enabled
	r.mu.Unlock()
	if !on {
		return Status{}, errDisabled
	}
	r.round(ctx, gateway, local, internal)
	return r.Status(), nil
}

// SyncNow asks the running loop to map immediately.
func (r *Runner) SyncNow() error {
	r.mu.Lock()
	on := r.status.Enabled && r.cancel != nil
	r.mu.Unlock()
	if !on {
		return errDisabled
	}
	select {
	case r.kick <- struct{}{}:
	default:
	}
	return nil
}

func (r *Runner) loop(ctx context.Context, gateway, local string, internal uint16) {
	defer func() {
		r.mu.Lock()
		if r.status.Enabled && r.cancel == nil {
			r.status.Running = false
		}
		if ctx.Err() != nil {
			r.status.Running = false
		}
		r.mu.Unlock()
	}()
	r.round(ctx, gateway, local, internal)
	timer := time.NewTimer(r.interval)
	defer timer.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-r.kick:
			r.round(ctx, gateway, local, internal)
			if !timer.Stop() {
				select {
				case <-timer.C:
				default:
				}
			}
			timer.Reset(r.interval)
		case <-timer.C:
			r.round(ctx, gateway, local, internal)
			timer.Reset(r.interval)
		}
	}
}

func (r *Runner) round(ctx context.Context, gateway, local string, internal uint16) {
	if ctx.Err() != nil {
		return
	}
	r.mu.Lock()
	refresh := r.refresh
	r.mu.Unlock()
	if refresh != nil {
		gateway, local, internal = refresh()
	}
	r.mu.Lock()
	if r.status.Enabled && ctx.Err() == nil {
		if gateway != "" {
			r.status.Gateway = gateway
		}
		if local != "" {
			r.status.LocalIP = local
		}
	}
	r.mu.Unlock()
	callCtx, cancel := context.WithTimeout(ctx, 4*time.Second)
	mapping, err := r.syncFn(callCtx, gateway, local, internal)
	cancel()
	r.mu.Lock()
	active := r.status.Enabled && ctx.Err() == nil
	r.mu.Unlock()
	if !active {
		return
	}
	if err != nil {
		r.mu.Lock()
		if r.status.Enabled && ctx.Err() == nil {
			r.status.Error = err.Error()
		}
		r.mu.Unlock()
		return
	}
	_, applyErr := r.apply(mapping)
	r.mu.Lock()
	defer r.mu.Unlock()
	if !r.status.Enabled || ctx.Err() != nil {
		return
	}
	if applyErr != nil {
		r.status.Error = applyErr.Error()
		return
	}
	r.status.Error = ""
	r.status.Gateway = mapping.Gateway
	r.status.LocalIP = mapping.LocalIP
	if mapping.ExternalIP != nil {
		r.status.ExternalIP = mapping.ExternalIP.String()
	}
	r.status.TCPPort = int(mapping.TCPPort)
	r.status.UDPPort = int(mapping.UDPPort)
	r.status.LastSync = time.Now()
}

var errDisabled = errString("NAT-PMP is off")

type errString string

func (e errString) Error() string { return string(e) }

func parse4(host string) string {
	ip := net.ParseIP(host)
	if ip == nil || ip.To4() == nil {
		return ""
	}
	return ip.To4().String()
}
