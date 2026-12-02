package md

import (
	"strings"
	"testing"
)

func TestValidProtocol(t *testing.T) {
	for _, c := range []struct {
		proto, data   string
		atPos, rewind int
		maxRewind     int
		want          bool
	}{
		{"mailto:", "mailto:a@b.com", 8, 1, 8, true},
		{"mailto:", " mailto:a@b.com", 9, 1, 9, true},
		{"mailto:", "(mailto:a@b.com", 9, 1, 9, true},
		{"mailto:", "xmailto:a@b.com", 9, 1, 8, true},
		{"mailto:", "xmailto:a@b.com", 9, 1, 9, false},
		{"mailto:", "1mailto:a@b.com", 9, 1, 9, false},
		{"mailto:", "to:a@b.com", 4, 1, 4, false},
		{"mailto:", "abcdefg:a@b.com", 9, 1, 9, false},
		{"xmpp:", "xmpp:a@b.com/r", 6, 1, 6, true},
		{"xmpp:", " xmpp:a@b.com/r", 7, 1, 7, true},
		{"xmpp:", "axmpp:a@b.com/r", 7, 1, 7, false},
		{"xmpp:", "pp:a@b.com", 4, 1, 4, false},
		{"xmpp:", "abcde:a@b.com", 7, 1, 7, false},
	} {
		if got := validProtocol(c.proto, c.data, c.atPos, c.rewind, c.maxRewind); got != c.want {
			t.Errorf("validProtocol(%q, %q, %d, %d, %d) = %v, want %v", c.proto, c.data, c.atPos, c.rewind, c.maxRewind, got, c.want)
		}
	}

	for _, c := range []struct{ md, html string }{
		{"mailto:user@example.com", `<p><a href="mailto:user@example.com">mailto:user@example.com</a></p>` + "\n"},
		{"see mailto:user@example.com.", `<p>see <a href="mailto:user@example.com">mailto:user@example.com</a>.</p>` + "\n"},
		{"xmailto:user@example.com", `<p>xmailto:<a href="mailto:user@example.com">user@example.com</a></p>` + "\n"},
		{"xmpp:user@example.com/resource", `<p><a href="xmpp:user@example.com/resource">xmpp:user@example.com/resource</a></p>` + "\n"},
		{"chat (xmpp:user@example.com/res)", `<p>chat (<a href="xmpp:user@example.com/res">xmpp:user@example.com/res</a>)</p>` + "\n"},
		{"axmpp:user@example.com/res", `<p>axmpp:<a href="mailto:user@example.com">user@example.com</a>/res</p>` + "\n"},
		{"foo:user@example.com", `<p>foo:<a href="mailto:user@example.com">user@example.com</a></p>` + "\n"},
		{"abcdefg:user@example.com", `<p>abcdefg:<a href="mailto:user@example.com">user@example.com</a></p>` + "\n"},
	} {
		if got := HTML(Parse(c.md)); got != c.html {
			t.Errorf("HTML(%q) = %q, want %q", c.md, got, c.html)
		}
	}
}

func TestUnclosedCommentsAST(t *testing.T) {
	noClose := "</" + strings.Repeat("<!--", 1000)
	for _, src := range []string{noClose, noClose + "x>"} {
		doc := Parse(src)
		if len(doc.Children) != 1 || len(doc.Children[0].Children) != 1 {
			t.Fatalf("unexpected tree shape for %d-byte unclosed comments", len(src))
		}
		txt := doc.Children[0].Children[0]
		if txt.Kind != Text || txt.Literal != src || txt.Span != (Span{0, len(src)}) {
			t.Errorf("got %s %v len=%d", txt.Kind, txt.Span, len(txt.Literal))
		}
	}

	closed := noClose + ">"
	doc := Parse(closed)
	inls := doc.Children[0].Children
	if len(inls) != 2 || inls[0].Kind != Text || inls[0].Literal != "</" || inls[0].Span != (Span{0, 2}) ||
		inls[1].Kind != InlineHTML || inls[1].Literal != closed[2:] || inls[1].Span != (Span{2, len(closed)}) {
		t.Fatalf("unexpected children for closed comment: len=%d", len(inls))
	}
}
