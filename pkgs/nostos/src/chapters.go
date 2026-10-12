package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

type chapter struct {
	Title string  `json:"title"`
	Start float64 `json:"start"`
	End   float64 `json:"end"`
}

// chapterize classifies a finished recording into talk/song/commercial
// segments and pushes them to Audiobookshelf as chapters. Failures here are
// logged, not fatal - a botched chapter push shouldn't take down the
// recording pipeline, which already succeeded by the time this runs.
func chapterize(mp3Path string) {
	absURL := os.Getenv("AUDIOBOOKSHELF_URL")
	absToken := os.Getenv("AUDIOBOOKSHELF_API_TOKEN")
	absLibraryID := os.Getenv("AUDIOBOOKSHELF_LIBRARY_ID")
	if absURL == "" || absToken == "" || absLibraryID == "" {
		log.Println("Audiobookshelf chaptering not configured, skipping")
		return
	}

	chapters, err := classify(mp3Path)
	if err != nil {
		log.Printf("Chapter classification failed: %v", err)
		return
	}
	if len(chapters) == 0 {
		log.Println("No chapters detected, skipping Audiobookshelf update")
		return
	}

	client := &absClient{baseURL: absURL, token: absToken}
	if err := client.scanLibrary(absLibraryID); err != nil {
		log.Printf("Audiobookshelf library scan failed: %v", err)
		return
	}

	itemID, err := client.findItemByFilename(absLibraryID, filepath.Base(mp3Path))
	if err != nil {
		log.Printf("Could not locate Audiobookshelf item for %s: %v", mp3Path, err)
		return
	}

	if err := client.setChapters(itemID, chapters); err != nil {
		log.Printf("Setting Audiobookshelf chapters failed: %v", err)
		return
	}

	log.Printf("Pushed %d chapters to Audiobookshelf item %s", len(chapters), itemID)
}

// classify shells out to the bundled Python classifier, which decodes the
// mp3, runs VAD to split speech from music, and fingerprints speech segments
// against a local rolling corpus to tell repeated commercials from talk.
func classify(mp3Path string) ([]chapter, error) {
	script := os.Getenv("NOSTOS_CLASSIFY_SCRIPT")
	if script == "" {
		return nil, fmt.Errorf("NOSTOS_CLASSIFY_SCRIPT not set")
	}
	// One corpus shared across shows: commercial breaks repeat across the
	// whole station's schedule, not just within a single show's own runs.
	corpusDir := filepath.Join(filepath.Dir(filepath.Dir(mp3Path)), ".fingerprints")

	cmd := exec.Command("python3", script, mp3Path, corpusDir)
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return nil, fmt.Errorf("%w: %s", err, stderr.String())
	}

	var chapters []chapter
	if err := json.Unmarshal(stdout.Bytes(), &chapters); err != nil {
		return nil, fmt.Errorf("parsing classifier output: %w", err)
	}
	return chapters, nil
}

type absClient struct {
	baseURL string
	token   string
}

func (c *absClient) do(method, path string, body any) ([]byte, error) {
	reqBody := &bytes.Buffer{}
	if body != nil {
		if err := json.NewEncoder(reqBody).Encode(body); err != nil {
			return nil, err
		}
	}

	req, err := http.NewRequest(method, c.baseURL+path, reqBody)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "Bearer "+c.token)
	req.Header.Set("Content-Type", "application/json")

	httpClient := &http.Client{Timeout: 30 * time.Second}
	resp, err := httpClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	respBody := new(bytes.Buffer)
	if _, err := respBody.ReadFrom(resp.Body); err != nil {
		return nil, err
	}
	if resp.StatusCode >= 300 {
		return nil, fmt.Errorf("%s %s: HTTP %d: %s", method, path, resp.StatusCode, respBody.String())
	}
	return respBody.Bytes(), nil
}

func (c *absClient) scanLibrary(libraryID string) error {
	_, err := c.do(http.MethodPost, "/api/libraries/"+libraryID+"/scan", nil)
	return err
}

type absItemsResponse struct {
	Results []struct {
		ID      string `json:"id"`
		RelPath string `json:"relPath"`
	} `json:"results"`
}

// findItemByFilename polls the library's item list for a short while, since
// Audiobookshelf's scan runs asynchronously and the new item may not be
// indexed the instant the scan request returns.
func (c *absClient) findItemByFilename(libraryID, filename string) (string, error) {
	deadline := time.Now().Add(2 * time.Minute)
	for time.Now().Before(deadline) {
		respBody, err := c.do(http.MethodGet, "/api/libraries/"+libraryID+"/items", nil)
		if err != nil {
			return "", err
		}
		var items absItemsResponse
		if err := json.Unmarshal(respBody, &items); err != nil {
			return "", err
		}
		for _, item := range items.Results {
			if filepath.Base(item.RelPath) == filename {
				return item.ID, nil
			}
		}
		time.Sleep(5 * time.Second)
	}
	return "", fmt.Errorf("timed out waiting for %s to appear in library %s", filename, libraryID)
}

// setChapters fully replaces the item's chapter list - Audiobookshelf's
// POST /api/items/:id/chapters is not incremental. (The public API docs say
// PATCH; verified against a real server that only POST is actually routed.)
func (c *absClient) setChapters(itemID string, chapters []chapter) error {
	_, err := c.do(http.MethodPost, "/api/items/"+itemID+"/chapters", map[string]any{"chapters": chapters})
	return err
}
