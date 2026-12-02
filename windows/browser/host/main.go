package main

import (
	"crypto/rand"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

type request struct {
	Audio   string `json:"audio,omitempty"`
	URL     string `json:"url"`
	Name    string `json:"name"`
	Referer string `json:"referer,omitempty"`
}

func webURL(s string) bool {
	u, err := url.ParseRequestURI(s)
	return err == nil && (u.Scheme == "http" || u.Scheme == "https") && u.Hostname() != "" && u.User == nil && len(s) <= 16384
}

func receive(in io.Reader) (request, error) {
	var size uint32
	var r request
	if err := binary.Read(in, binary.LittleEndian, &size); err != nil || size == 0 || size > 65536 {
		return r, errors.New("无效请求")
	}
	raw := make([]byte, size)
	if _, err := io.ReadFull(in, raw); err != nil {
		return r, err
	}
	if json.Unmarshal(raw, &r) != nil || !webURL(r.URL) || (r.Audio != "" && !webURL(r.Audio)) || len(r.Name) > 512 || (r.Referer != "" && !webURL(r.Referer)) {
		return r, errors.New("下载地址无效")
	}
	return r, nil
}

// Resolve the folder handle so both names in Rename address the same volume
// even when Windows virtualizes a packaged launcher's AppData writes.
func physicalDirectory(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	buf := make([]uint16, 32768)
	api := syscall.NewLazyDLL("kernel32.dll").NewProc("GetFinalPathNameByHandleW")
	n, _, winErr := api.Call(f.Fd(), uintptr(unsafe.Pointer(&buf[0])), uintptr(len(buf)), 0)
	if n == 0 || n >= uintptr(len(buf)) {
		return "", winErr
	}
	return syscall.UTF16ToString(buf[:n]), nil
}

func submit(r request) error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	desktop := filepath.Join(filepath.Dir(exe), "EAXExtractor.exe")
	dir := filepath.Join(os.Getenv("LOCALAPPDATA"), "EAXExtractor", "BrowserInbox")
	if err = os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	dir, err = physicalDirectory(dir)
	if err != nil {
		return err
	}
	token := make([]byte, 16)
	if _, err = rand.Read(token); err != nil {
		return err
	}
	base := filepath.Join(dir, hex.EncodeToString(token))
	raw, _ := json.Marshal(r)
	temp, err := os.OpenFile(base+".tmp", os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	defer os.Remove(base + ".tmp")
	_, err = temp.Write(raw)
	if err == nil {
		err = temp.Sync()
	}
	cerr := temp.Close()
	if err != nil {
		return err
	}
	if cerr != nil {
		return cerr
	}
	cmd := exec.Command(desktop)
	if err = cmd.Start(); err != nil {
		return errors.New("无法启动 EAX提取器")
	}
	cmd.Process.Release()
	if err = os.Rename(base+".tmp", base+".offer"); err != nil {
		return err
	}
	// Only the desktop or the timeout path can win the atomic claim.
	deadline := time.Now().Add(18 * time.Second)
	for {
		if b, e := os.ReadFile(base + ".result"); e == nil {
			os.Remove(base + ".result")
			if string(b) == "ok" {
				return nil
			}
			return errors.New("EAX 添加任务失败")
		}
		if time.Now().After(deadline) {
			if os.Remove(base+".offer") == nil {
				return errors.New("EAX 未就绪")
			}
			if time.Since(deadline) > 45*time.Second {
				return errors.New("未收到队列确认，请检查 EAX 下载记录")
			}
		}
		time.Sleep(100 * time.Millisecond)
	}
}

func main() {
	msg := map[string]interface{}{"ok": false}
	r, err := receive(os.Stdin)
	if err == nil {
		err = submit(r)
	}
	if err == nil {
		msg["ok"] = true
	} else {
		msg["error"] = strings.TrimSpace(err.Error())
	}
	raw, _ := json.Marshal(msg)
	binary.Write(os.Stdout, binary.LittleEndian, uint32(len(raw)))
	os.Stdout.Write(raw)
}
