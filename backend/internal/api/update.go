package api

import (
	"net/http"
	"time"

	"i2pd-desktop/backend/internal/process"
	"i2pd-desktop/backend/internal/updater"
)

func (s *Server) updater() *updater.Client {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.Updater == nil {
		s.Updater = updater.New()
		s.Updater.StopRouter = s.stopManagedRouter
	}
	return s.Updater
}

func (s *Server) stopManagedRouter() error {
	if s.Proc == nil {
		return nil
	}
	cfg := s.loadConfig()
	if s.Proc.Running() {
		_ = s.controlClient(cfg).ShutdownGraceful()
		deadline := time.Now().Add(12 * time.Second)
		for time.Now().Before(deadline) && s.Proc.Running() {
			time.Sleep(300 * time.Millisecond)
		}
	}
	return s.Proc.Stop(process.QuitTimeout)
}

func (s *Server) handleUpdateCheck(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	if s.WebMode {
		writeJSON(w, http.StatusOK, map[string]any{"state": "idle", "canSelfUpdate": false, "error": "updater is unavailable in web mode"})
		return
	}
	writeJSON(w, http.StatusOK, s.updater().Check(r.Context()))
}

func (s *Server) handleUpdateStatus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	if s.WebMode {
		writeJSON(w, http.StatusOK, map[string]any{"state": "idle", "canSelfUpdate": false})
		return
	}
	writeJSON(w, http.StatusOK, s.updater().Snapshot())
}

func (s *Server) handleUpdateInstall(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if s.WebMode {
		writeErr(w, http.StatusBadRequest, "updater is unavailable in web mode")
		return
	}
	st, err := s.updater().Install()
	if err != nil {
		writeJSON(w, http.StatusConflict, map[string]any{
			"error":  err.Error(),
			"status": st,
		})
		return
	}
	writeJSON(w, http.StatusAccepted, st)
}

func (s *Server) handleUpdateRestart(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if s.WebMode {
		writeErr(w, http.StatusBadRequest, "updater is unavailable in web mode")
		return
	}
	st, err := s.updater().Restart()
	if err != nil {
		writeJSON(w, http.StatusConflict, map[string]any{
			"error":  err.Error(),
			"status": st,
		})
		return
	}
	writeJSON(w, http.StatusOK, st)
}
