package proc

import (
	"slices"
	"testing"
	"unicode/utf16"
)

func block(s string) []uint16 { return utf16.Encode([]rune(s)) }

func TestEnvBlockSplitsAtEachNulAndStopsAtTheEmptyOne(t *testing.T) {
	got := envBlock(block("=C:=C:\\src\x00CLAUDE_CONFIG_DIR=C:\\a\\claude\\work\x00NAME=Ngô 🙂\x00\x00LEFT=over\x00"))
	want := []string{`=C:=C:\src`, `CLAUDE_CONFIG_DIR=C:\a\claude\work`, "NAME=Ngô 🙂"}
	if !slices.Equal(got, want) {
		t.Fatalf("envBlock = %q, want %q", got, want)
	}
}

func TestEnvBlockDropsAnEntryCutOffBeforeItsNul(t *testing.T) {
	if got := envBlock(block("A=1\x00B=tru")); !slices.Equal(got, []string{"A=1"}) {
		t.Fatalf("envBlock = %q", got)
	}
	if got := envBlock(nil); got != nil {
		t.Fatalf("envBlock(nil) = %q", got)
	}
}
