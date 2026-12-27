package fs

import (
	"os"
	"testing"
)

// TestAudit_WAL3_OpenWriterDropsDirSyncWrapper proves that OpenWriter returns a raw *os.File
// instead of *fs.File, so a newly created segment reopened after restart before its first Sync()
// NEVER fsyncs its parent directory!
func TestAudit_WAL3_OpenWriterDropsDirSyncWrapper(t *testing.T) {
	dir := t.TempDir()
	f := New()

	wf1, err := f.Create(dir, "00000000000000000001-0000000000000000.wal", 4096)
	if err != nil {
		t.Fatal(err)
	}
	if _, ok := wf1.(*File); !ok {
		t.Fatalf("expected Create to return *fs.File, got %T", wf1)
	}
	// Close without calling Sync() — simulating restart/crash after segment creation before first Append().
	wf1.Close()

	// On recovery, Filer.RecoverTail calls vfs.OpenWriter():
	wf2, err := f.OpenWriter(dir, "00000000000000000001-0000000000000000.wal")
	if err != nil {
		t.Fatal(err)
	}
	defer wf2.Close()

	if _, ok := wf2.(*File); ok {
		t.Fatal("OpenWriter returned *fs.File (unexpected)")
	}
	if _, ok := wf2.(*os.File); !ok {
		t.Fatalf("expected raw *os.File, got %T", wf2)
	}
	t.Logf("CONFIRMED: Create returned %T (with syncDir wrapper), OpenWriter returned raw %T (syncDir NEVER called!)", wf1, wf2)
}
