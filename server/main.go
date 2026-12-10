// pz-livemap server
//
// Single static binary. Reads the players.json file written by the
// PZLiveMap Lua mod and serves it, alongside the pre-rendered tile
// pyramid and the web frontend. No runtime dependencies - stdlib only.
//
// Works standalone next to any PZ hosting setup (manual, LGSM,
// Pterodactyl, AMP Generic Module, whatever). Configure via config.json
// next to the binary, or flags/env if you prefer.
package main

import (
	"encoding/json"
	"flag"
	"log"
	"net/http"
	"os"
	"time"
)

type Config struct {
	ListenAddr  string `json:"listen_addr"`
	PlayersJSON string `json:"players_json"`
	TilesDir    string `json:"tiles_dir"`
	FrontendDir string `json:"frontend_dir"`
}

func defaultConfig() Config {
	return Config{
		ListenAddr:  "127.0.0.1:8091",
		PlayersJSON: "./data/players.json",
		TilesDir:    "./tiles",
		FrontendDir: "./frontend",
	}
}

func loadConfig(path string) Config {
	cfg := defaultConfig()

	if _, err := os.Stat(path); err != nil {
		log.Printf("no config file at %s, using defaults", path)
		return cfg
	}

	f, err := os.Open(path)
	if err != nil {
		log.Printf("could not open config %s: %v (using defaults)", path, err)
		return cfg
	}
	defer f.Close()

	if err := json.NewDecoder(f).Decode(&cfg); err != nil {
		log.Printf("could not parse config %s: %v (using defaults)", path, err)
		return defaultConfig()
	}
	return cfg
}

func main() {
	configPath := flag.String("config", "config.json", "path to config.json")
	listenAddr := flag.String("listen", "", "override listen address, e.g. 127.0.0.1:8091")
	playersJSON := flag.String("players-json", "", "override path to players.json written by the PZLiveMap mod")
	flag.Parse()

	cfg := loadConfig(*configPath)
	if *listenAddr != "" {
		cfg.ListenAddr = *listenAddr
	}
	if *playersJSON != "" {
		cfg.PlayersJSON = *playersJSON
	}

	log.Printf("pz-livemap starting")
	log.Printf("  listen:       %s", cfg.ListenAddr)
	log.Printf("  players.json: %s", cfg.PlayersJSON)
	log.Printf("  tiles dir:    %s", cfg.TilesDir)
	log.Printf("  frontend dir: %s", cfg.FrontendDir)

	if _, err := os.Stat(cfg.PlayersJSON); err != nil {
		log.Printf("WARNING: players.json not found yet at %s - map will show no players until the PZLiveMap mod writes it", cfg.PlayersJSON)
	}

	mux := http.NewServeMux()

	mux.HandleFunc("/api/health", func(w http.ResponseWriter, r *http.Request) {
		_, err := os.Stat(cfg.PlayersJSON)
		writeJSON(w, map[string]any{
			"ok":                true,
			"players_file_found": err == nil,
		})
	})

	mux.HandleFunc("/api/players", func(w http.ResponseWriter, r *http.Request) {
		data, err := os.ReadFile(cfg.PlayersJSON)
		if err != nil {
			// Fail soft: no players.json yet (server just started, or mod
			// not installed) shouldn't 500 the map, just show it empty.
			writeJSON(w, map[string]any{"updated": 0, "players": []any{}})
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "no-store")
		w.Write(data)
	})

	mux.Handle("/tiles/", http.StripPrefix("/tiles/", http.FileServer(http.Dir(cfg.TilesDir))))
	mux.Handle("/", http.FileServer(http.Dir(cfg.FrontendDir)))

	srv := &http.Server{
		Addr:         cfg.ListenAddr,
		Handler:      logRequests(mux),
		ReadTimeout:  10 * time.Second,
		WriteTimeout: 10 * time.Second,
	}

	log.Printf("serving on http://%s", cfg.ListenAddr)
	if err := srv.ListenAndServe(); err != nil {
		log.Fatal(err)
	}
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	json.NewEncoder(w).Encode(v)
}

func logRequests(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		next.ServeHTTP(w, r)
		if r.URL.Path != "/api/players" { // this gets polled every 2s, too noisy to log
			log.Printf("%s %s %s", r.Method, r.URL.Path, time.Since(start))
		}
	})
}
