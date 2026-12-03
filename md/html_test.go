package md

import (
	"slices"
	"testing"
)

func TestLinks(t *testing.T) {
	src := "Hi [@Alice](user:42), see [[Note|this]] and https://example.com.\n\n" +
		"> [![chart](file:9f3c)](https://example.com/big)\n\n[ref]: /there\n\n[ref] `[not](a link)`\n"
	var got []string
	for _, l := range Links(Parse(src)) {
		got = append(got, l.Kind.String()+" "+l.Dest+" "+Plain(l)+" "+src[l.Start:l.End])
	}
	want := []string{
		"link user:42 @Alice [@Alice](user:42)",
		"link Note this [[Note|this]]",
		"link https://example.com https://example.com https://example.com",
		"link https://example.com/big chart [![chart](file:9f3c)](https://example.com/big)",
		"image file:9f3c chart ![chart](file:9f3c)",
		"link /there ref [ref]",
	}
	if !slices.Equal(got, want) {
		t.Errorf("got  %q\nwant %q", got, want)
	}
}

func TestRendererURL(t *testing.T) {
	r := Renderer{URL: func(n *Node) string {
		switch {
		case n.Form == LinkWiki:
			return "/notes/" + n.Dest
		case n.Dest == "user:42":
			return ""
		case n.Dest == "file:1":
			return "javascript:alert(1)"
		}
		return n.Dest
	}}
	for _, c := range []struct{ md, html string }{
		{"[[Note|this]]", `<p><a href="/notes/Note">this</a></p>` + "\n"},
		{"[@Alice](user:42)", "<p><a>@Alice</a></p>\n"},
		{"[x](file:1) ![y](file:1)", "<p><a>x</a> y</p>\n"},
		{"![pic *one*](/p.png)", `<p><img src="/p.png" alt="pic one" /></p>` + "\n"},
		{"[x](javascript:alert(1))", "<p><a>x</a></p>\n"},
	} {
		if got := r.HTML(Parse(c.md)); got != c.html {
			t.Errorf("%q: got %q, want %q", c.md, got, c.html)
		}
	}
}

func TestInlineHTML(t *testing.T) {
	for _, c := range []struct{ md, html string }{
		{"*a* b", "<p><em>a</em> b</p>\n"},
		{"**a** b", "<p><strong>a</strong> b</p>\n"},
		{"*a **b** c*", "<p><em>a <strong>b</strong> c</em></p>\n"},
		{"**x *y***", "<p><strong>x <em>y</em></strong></p>\n"},
		{"~~gone~~ and ==hi==", "<p><del>gone</del> and <mark>hi</mark></p>\n"},
		{"~~a *b* c~~", "<p><del>a <em>b</em> c</del></p>\n"},
		{"==a **b** c==", "<p><mark>a <strong>b</strong> c</mark></p>\n"},
	} {
		if got := (Renderer{}).HTML(Parse(c.md)); got != c.html {
			t.Errorf("%q: got %q, want %q", c.md, got, c.html)
		}
	}
}

func TestSafeURL(t *testing.T) {
	for _, c := range []struct {
		url  string
		want bool
	}{
		{"", true},
		{"/notes/foo", true},
		{"#section", true},
		{"foo/bar:baz", true},
		{"https://example.com", true},
		{"http://example.com", true},
		{"mailto:user@example.com", true},
		{"xmpp:user@example.com/res", true},
		{"user:42", true},
		{"verylongscheme:foo", true},
		{"javascriptx:alert(1)", true},
		{"data:image/png;base64,iVBORw0KGgo=", true},
		{"data:image/png,abc", true},
		{"data:image/gif;base64,R0lGODlh", true},
		{"data:image/gif,abc", true},
		{"data:image/jpeg;base64,/9j/4AAQ", true},
		{"data:image/jpeg,abc", true},
		{"data:image/webp;base64,UklGRg==", true},
		{"data:image/webp,abc", true},
		{"DATA:IMAGE/PNG;base64,AA==", true},
		{"Data:Image/Webp,abc", true},
		{"javascript:alert(1)", false},
		{"JAVASCRIPT:alert(1)", false},
		{"JaVaScRiPt:alert(1)", false},
		{" javascript:alert(1)", false},
		{"\tjavascript:alert(1)", false},
		{"\njavascript:alert(1)", false},
		{"\rjavascript:alert(1)", false},
		{"\x00javascript:alert(1)", false},
		{"\x1fjavascript:alert(1)", false},
		{"\x7fjavascript:alert(1)", false},
		{"java\tscript:alert(1)", false},
		{"java\nscript:alert(1)", false},
		{"java\rscript:alert(1)", false},
		{"java\x00script:alert(1)", false},
		{"java\x7fscript:alert(1)", false},
		{"javascript :alert(1)", false},
		{" \t\x01Java\nScript\x7f :alert(1)", false},
		{"vbscript:msgbox(1)", false},
		{" vb\tscript:msgbox(1)", false},
		{"file:///etc/passwd", false},
		{" fi\nle:///etc/passwd", false},
		{"data:text/html,<script>alert(1)</script>", false},
		{"data:image/svg+xml,<svg onload=alert(1)>", false},
		{"data:image/png+evil,abc", false},
		{"data:image/gif+evil;base64,AA==", false},
		{"data:image/jpeg2000,abc", false},
		{"data:image/webp2;base64,AA==", false},
		{"data:image/png", false},
		{"data:image/png\t,abc", false},
		{"data:,hello", false},
		{" data:image/png;base64,AA==", false},
		{"da\tta:image/png;base64,AA==", false},
		{"da\tta:text/html,<script>alert(1)</script>", false},
	} {
		if got := safeURL(c.url); got != c.want {
			t.Errorf("safeURL(%q) = %v, want %v", c.url, got, c.want)
		}
	}

	for _, c := range []struct{ md, html string }{
		{"[x](java&#x09;script:alert(1))", "<p><a>x</a></p>\n"},
		{"[x](java&#x09;script&#x3a;alert(1))", "<p><a>x</a></p>\n"},
		{"[x](&#x20;javascript:alert(1))", "<p><a>x</a></p>\n"},
		{"[x](data:image/png+evil,x)", "<p><a>x</a></p>\n"},
		{"![ok](data:image/png;base64,AA==)", `<p><img src="data:image/png;base64,AA==" alt="ok" /></p>` + "\n"},
		{"![bad](data:image/svg+xml,x)", "<p>bad</p>\n"},
	} {
		if got := HTML(Parse(c.md)); got != c.html {
			t.Errorf("HTML(%q) = %q, want %q", c.md, got, c.html)
		}
	}
}
