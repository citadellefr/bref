package bref

import (
	"encoding/json"
	"fmt"
	"math"
	"slices"
	"strings"
	"testing"
	"unicode/utf16"
	"unicode/utf8"

	"github.com/citadellefr/trame"
	"github.com/citadellefr/trame/ot"
	"github.com/citadellefr/trame/trametest"
)

const newThread = `{"o":"new","id":"t1","t":"thread","k":"V"},` +
	`{"o":"new","id":"m1","t":"msg","p":"t1","k":"V","a":{"by":"1","name":"Alice","text":"Why?"}}`

func TestCommentsAreKeptBesideTheNote(t *testing.T) {
	store := trametest.NewStore()
	store.Data["n.md"] = []byte("Hello wide world")
	h := NewHub(store, fast)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Name: "Alice", Client: "a"})

	// "wide" is what the thread is about, and Alice types a word before it
	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":6},{"r":4,"a":{"c.t1":"1"}}]},` + newThread + `]}`)
	alice.Expect("ack")
	f := alice.Expect("op")
	if f.SID != 0 || !strings.Contains(string(f.D), `"o":"set","id":"m1","a":{"at":`) {
		t.Fatalf("the server dates the message: %s", f.D)
	}
	alice.Send(`{"t":"op","n":2,"v":2,"d":[{"o":"txt","id":"body","x":[{"r":6},{"i":"very ","a":{"by":"1"}}]}]}`)
	alice.Expect("ack")
	<-store.Saves
	alice.Expect("saved")
	alice.Leave()

	var m metaNote
	if err := json.Unmarshal(store.Meta["n.md"], &m); err != nil {
		t.Fatal(err)
	}
	if len(m.Threads) != 1 || m.Threads[0].Ranges[0] != [2]int{11, 15} || m.Threads[0].Msgs[0].Text != "Why?" ||
		m.Threads[0].Msgs[0].At == 0 || m.By[0] != (metaRun{6, 11, "1"}) {
		t.Fatalf("meta = %s", store.Meta["n.md"])
	}

	bob, _, doc := join(t, h, "n.md", trame.Peer{ID: "2", Name: "Bob", Client: "b"})
	for _, want := range []string{`"id":"t1","t":"thread"`, `"x":[{"i":"Hello "},{"i":"very ","a":{"by":"1"}},{"i":"wide","a":{"c.t1":"1"}}`, `"id":"m1","t":"msg","p":"t1"`} {
		if !strings.Contains(string(doc.D), want) {
			t.Fatalf("reopened without %s: %s", want, doc.D)
		}
	}
	bob.Quiet()
}

func TestCommentsAreRefusedWhereNothingKeepsThem(t *testing.T) {
	store := trametest.NewStore()
	h := NewHub(struct{ trame.Store }{store}, fast)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Name: "Alice", Client: "a"})
	alice.Send(`{"t":"op","n":1,"v":0,"d":[` + newThread + `]}`)
	alice.Expect("nack")
	alice.Send(`{"t":"op","n":2,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":1,"a":{"c.t1":"1"}}]}]}`)
	alice.Expect("nack")
}

func TestCommentsBelongToTheirAuthor(t *testing.T) {
	store := trametest.NewStore()
	h := NewHub(store, fast)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Name: "Alice", Client: "a"})
	bob, _, _ := join(t, h, "n.md", trame.Peer{ID: "2", Name: "Bob", Client: "b"})
	alice.Expect("join")

	alice.Send(`{"t":"op","n":1,"v":0,"d":[` + newThread + `]}`)
	alice.Expect("ack")
	alice.Expect("op")
	bob.Expect("op")
	bob.Expect("op")

	for i, op := range []string{
		// signed as someone else
		`{"o":"new","id":"m2","t":"msg","p":"t1","k":"W","a":{"by":"1","name":"Alice","text":"hi"}}`,
		// dated by the client
		`{"o":"new","id":"m2","t":"msg","p":"t1","k":"W","a":{"by":"2","name":"Bob","text":"hi","at":"1"}}`,
		// somewhere else than a thread
		`{"o":"new","id":"m2","t":"msg","p":"body","k":"W","a":{"by":"2","name":"Bob","text":"hi"}}`,
		// the message of another
		`{"o":"set","id":"m1","a":{"text":"mine"}}`,
		`{"o":"del","id":"m1"}`,
		// a thread with the message of another
		`{"o":"del","id":"t1"}`,
		// anything else
		`{"o":"set","id":"t1","a":{"x":"1"}}`,
	} {
		bob.Send(`{"t":"op","n":` + string(rune('1'+i)) + `,"v":2,"d":[` + op + `]}`)
		if f := bob.Expect("nack"); f.Error == "" {
			t.Fatalf("%s: %+v", op, f)
		}
	}

	// resolving is for everyone, answering too
	bob.Send(`{"t":"op","n":8,"v":2,"d":[{"o":"set","id":"t1","a":{"done":true}},` +
		`{"o":"new","id":"m2","t":"msg","p":"t1","k":"W","a":{"by":"2","name":"Bob","text":"Because"}}]}`)
	bob.Expect("ack")
	bob.Expect("op")
	alice.Expect("op")
	alice.Expect("op")
	alice.Send(`{"t":"op","n":2,"v":4,"d":[{"o":"del","id":"m1"}]}`)
	alice.Expect("ack")
}

func TestNotesChangedBesideTheirMetaKeepWhatCanBeKept(t *testing.T) {
	store := trametest.NewStore()
	store.Data["n.md"] = []byte("one two three")
	h := NewHub(store, fast)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Name: "Alice", Client: "a"})
	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":4},{"r":3,"a":{"c.t1":"1"}},{"r":6},{"i":"!","a":{"by":"1"}}]},` + newThread + `]}`)
	alice.Expect("ack")
	alice.Expect("op")
	<-store.Saves
	alice.Expect("saved")
	alice.Leave()

	// someone rewrote the end of the file, and the start
	store.Data["n.md"] = []byte("1 one two 3 four")
	_, _, doc := join(t, h, "n.md", trame.Peer{ID: "2", Name: "Bob", Client: "b"})
	if !strings.Contains(string(doc.D), `{"i":"two","a":{"c.t1":"1"}}`) || strings.Contains(string(doc.D), `{"by"`) {
		t.Fatalf("doc = %s", doc.D)
	}
}

func TestVersionsAreToldWithTheirEditors(t *testing.T) {
	store := trametest.NewStore()
	type saved struct {
		data    string
		authors []string
	}
	got := make(chan saved, 4)
	opt := fast
	opt.OnSave = func(_ string, data []byte, authors []string) { got <- saved{string(data), authors} }
	h := NewHub(store, opt)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Client: "a"})
	bob, _, _ := join(t, h, "n.md", trame.Peer{ID: "2", Client: "b"})
	alice.Expect("join")
	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"i":"a"}]}]}`)
	bob.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"i":"b"}]}]}`)
	s := <-got
	if len(s.authors) != 2 || s.authors[0] != "1" || s.authors[1] != "2" || !strings.ContainsAny(s.data, "ab") {
		t.Fatalf("saved %+v", s)
	}
}

func newTextTree(t *testing.T, content string) *ot.Tree {
	t.Helper()
	doc, _, err := trame.Text("n.md", []byte(content))
	if err != nil {
		t.Fatalf("trame.Text: %v", err)
	}
	return doc
}

func u16(s string) []uint16 {
	return utf16.Encode([]rune(s))
}

func TestValidIDAndAnchor(t *testing.T) {
	cases := []struct {
		id   string
		want bool
	}{
		{"", false},
		{"a", true},
		{"t1", true},
		{"!thread_1-a.b~", true},
		{strings.Repeat("x", maxID), true},
		{strings.Repeat("x", maxID+1), false},
		{" ", false},
		{"t 1", false},
		{" t1", false},
		{"t1 ", false},
		{"t\t1", false},
		{"t\n1", false},
		{"t\x001", false},
		{"t\x1f1", false},
		{"t\x7f1", false},
		{"té", false},
		{"😀", false},
	}
	for _, tc := range cases {
		if got := validID(tc.id); got != tc.want {
			t.Errorf("validID(%q) = %v, want %v", tc.id, got, tc.want)
		}
		if got := isAnchor(anchor + tc.id); got != tc.want {
			t.Errorf("isAnchor(%q) = %v, want %v", anchor+tc.id, got, tc.want)
		}
	}
	for _, bad := range []string{"", "c", "x.t1", "C.t1"} {
		if isAnchor(bad) {
			t.Errorf("isAnchor(%q) = true, want false", bad)
		}
	}
}

func TestAbsAndTruncate(t *testing.T) {
	for _, tc := range [][2]int{{-42, 42}, {-1, 1}, {0, 0}, {1, 1}, {42, 42}} {
		if got := abs(tc[0]); got != tc[1] {
			t.Errorf("abs(%d) = %d, want %d", tc[0], got, tc[1])
		}
	}

	s := "aé😀b" // 1 + 2 + 4 + 1 = 8 bytes
	for _, tc := range []struct {
		limit int
		want  string
	}{
		{-1, ""},
		{0, ""},
		{1, "a"},
		{2, "a"},
		{3, "aé"},
		{4, "aé"},
		{6, "aé"},
		{7, "aé😀"},
		{8, s},
		{20, s},
	} {
		got := truncate(s, tc.limit)
		if got != tc.want || !utf8.ValidString(got) {
			t.Errorf("truncate(%q, %d) = %q, want %q", s, tc.limit, got, tc.want)
		}
	}
}

func TestNewRemap(t *testing.T) {
	cases := []struct {
		name               string
		old, cur           []uint16
		head, oldEnd, newE int
	}{
		{"both empty", nil, nil, 0, 0, 0},
		{"old empty", nil, u16("abc"), 0, 0, 3},
		{"cur empty", u16("abc"), nil, 0, 3, 0},
		{"identical", u16("hello"), u16("hello"), 5, 5, 5},
		{"middle insert", u16("abcd"), u16("abXXcd"), 2, 2, 4},
		{"middle delete", u16("abXXcd"), u16("abcd"), 2, 4, 2},
		{"middle replace", u16("ab12cd"), u16("ab345cd"), 2, 4, 5},
		{"prefix change", u16("old end"), u16("new end"), 0, 3, 3},
		{"suffix change", u16("start old"), u16("start new"), 6, 9, 9},
		{"shrink repeated", u16("aaa"), u16("aa"), 2, 3, 2},
		{"grow repeated", u16("aa"), u16("aaa"), 2, 2, 3},
		{"emoji identical", u16("a😀b"), u16("a😀b"), 4, 4, 4},
		{"emoji high match", u16("a😀b"), u16("a😁b"), 1, 3, 3},
		{"emoji low match", []uint16{'a', 0xD800, 0xDC00, 'b'}, []uint16{'a', 0xD801, 0xDC00, 'b'}, 1, 3, 3},
		{"emoji insert", u16("a😀b"), u16("a😀😀b"), 3, 3, 5},
	}
	for _, tc := range cases {
		r := newRemap(tc.old, tc.cur)
		if r.head != tc.head || r.oldEnd != tc.oldEnd || r.newEnd != tc.newE {
			t.Errorf("%s: got (%d, %d, %d), want (%d, %d, %d)",
				tc.name, r.head, r.oldEnd, r.newEnd, tc.head, tc.oldEnd, tc.newE)
		}
		if inSurrogate(r.old, r.head) || inSurrogate(r.old, r.oldEnd) || inSurrogate(r.cur, r.newEnd) {
			t.Errorf("%s: remap splits surrogate pair", tc.name)
		}
	}
}

func TestRemapPassageAndRuns(t *testing.T) {
	// "alpha beta gamma delta" -> "alpha DELTA beta EPSILON delta"
	// head = 6 ("alpha "), oldEnd = 16 (" delta"), newEnd = 24 (" delta")
	r := newRemap(u16("alpha beta gamma delta"), u16("alpha DELTA beta EPSILON delta"))

	// before changed zone
	if a, b := r.passage(0, 5); a != 0 || b != 5 {
		t.Errorf("prefix passage = (%d,%d), want (0,5)", a, b)
	}
	// after changed zone (shifted by +8)
	if a, b := r.passage(17, 22); a != 25 || b != 30 {
		t.Errorf("suffix passage = (%d,%d), want (25,30)", a, b)
	}
	// moved inside changed zone ("beta" moved from 6..10 to 12..16)
	if a, b := r.passage(6, 10); a != 12 || b != 16 {
		t.Errorf("moved passage = (%d,%d), want (12,16)", a, b)
	}
	// replaced inside changed zone ("gamma" gone -> replaced middle 6..24)
	if a, b := r.passage(11, 16); a != 6 || b != 24 {
		t.Errorf("replaced passage = (%d,%d), want (6,24)", a, b)
	}

	// nearest picks occurrence closest to original position, leftmost on ties
	rDup := newRemap(u16("x foo y z"), u16("foo a b foo c"))
	if a, b := rDup.passage(2, 5); a != 0 || b != 3 {
		t.Errorf("nearest left = (%d,%d), want (0,3)", a, b)
	}
	rDup2 := newRemap(u16("a b c d foo e"), u16("foo 1 2 3 foo 4"))
	if a, b := rDup2.passage(8, 11); a != 10 || b != 13 {
		t.Errorf("nearest right = (%d,%d), want (10,13)", a, b)
	}
	if got := nearest(u16("ab..ab"), u16("ab"), 2); got != 0 {
		t.Errorf("nearest tie = %d, want 0", got)
	}
	if got := nearest(u16("abc"), nil, 0); got != -1 {
		t.Errorf("nearest empty words = %d, want -1", got)
	}

	// deleted middle: passage inside disappears; overlapping prefix keeps prefix
	rDel := newRemap(u16("hello world!"), u16("hello !"))
	if a, b := rDel.passage(6, 11); a != 0 || b != 0 {
		t.Errorf("deleted passage = (%d,%d), want (0,0)", a, b)
	}
	if a, b := rDel.passage(2, 11); a != 2 || b != 6 {
		t.Errorf("partially deleted passage = (%d,%d), want (2,6)", a, b)
	}

	// runs: prefix, suffix, spanning changed zone (split into 2), inside changed zone (none)
	if got := r.runs(0, 5); !slices.Equal(got, [][2]int{{0, 5}}) {
		t.Errorf("prefix runs = %v", got)
	}
	if got := r.runs(17, 22); !slices.Equal(got, [][2]int{{25, 30}}) {
		t.Errorf("suffix runs = %v", got)
	}
	if got := r.runs(0, 22); !slices.Equal(got, [][2]int{{0, 6}, {24, 30}}) {
		t.Errorf("spanning runs = %v, want [[0 6] [24 30]]", got)
	}
	if got := r.runs(7, 15); len(got) != 0 {
		t.Errorf("changed-only runs = %v, want empty", got)
	}

	// out-of-bounds, negative, empty, inverted, surrogate-splitting inputs
	rEmoji := newRemap(u16("a😀b"), u16("a😀b"))
	badRanges := [][2]int{
		{-1, 2},
		{-5, -1},
		{0, 0},
		{3, 3},
		{4, 2},
		{0, 5},
		{10, 20},
		{math.MinInt, 2},
		{0, math.MaxInt},
		{math.MinInt, math.MaxInt},
		{2, 4}, // inside surrogate pair at 2
		{0, 2}, // ends inside surrogate pair at 2
	}
	for _, br := range badRanges {
		if a, b := rEmoji.passage(br[0], br[1]); a != 0 || b != 0 {
			t.Errorf("passage(%d,%d) = (%d,%d), want (0,0)", br[0], br[1], a, b)
		}
		if got := rEmoji.runs(br[0], br[1]); len(got) != 0 {
			t.Errorf("runs(%d,%d) = %v, want empty", br[0], br[1], got)
		}
	}

	rEmpty := newRemap(nil, nil)
	if a, b := rEmpty.passage(0, 1); a != 0 || b != 0 {
		t.Errorf("empty passage = (%d,%d)", a, b)
	}
	if got := rEmpty.runs(0, 1); len(got) != 0 {
		t.Errorf("empty runs = %v", got)
	}
}

func TestPaint(t *testing.T) {
	if d := paint([]span{{0, 2, By, "1"}}, 0); d != nil {
		t.Fatalf("paint n=0 = %v, want nil", d)
	}
	if d := paint([]span{{0, 2, By, "1"}}, -5); d != nil {
		t.Fatalf("paint n<0 = %v, want nil", d)
	}

	spans := []span{
		{-5, 2, By, "bad"},
		{0, 100, By, "bad"},
		{5, 2, By, "bad"},
		{3, 3, By, "bad"},
		{math.MinInt, math.MaxInt, By, "bad"},
		{0, 2, "", "1"},
		{0, 2, By, ""},
		{1, 5, By, "1"},
		{3, 7, By, "2"},
		{2, 6, "c.t1", "1"},
	}
	d := paint(spans, 10)
	if err := d.Check(); err != nil {
		t.Fatalf("paint delta invalid: %v", err)
	}
	if d.BaseLen() > 10 {
		t.Fatalf("paint BaseLen = %d > 10", d.BaseLen())
	}
	// Determinism on overlapping same-key spans: last span ("2") wins on [3,5)
	for range 10 {
		if got := paint(spans, 10); !slices.EqualFunc(got, d, func(a, b ot.Op) bool {
			return a.Retain == b.Retain && len(a.Attrs) == len(b.Attrs) &&
				a.Attrs[By] == b.Attrs[By] && a.Attrs["c.t1"] == b.Attrs["c.t1"]
		}) {
			t.Fatalf("paint non-deterministic: %+v vs %+v", got, d)
		}
	}
	// Apply to a real doc of length 10 and verify resulting attributes
	doc := newTextTree(t, "012345678") // + '\n' = 10 UTF-16 units
	if err := doc.Apply(ot.Edit{{Op: ot.OpTxt, ID: Body, Text: d}}); err != nil {
		t.Fatalf("apply painted delta: %v", err)
	}
	var gotBy, gotAnchor strings.Builder
	for _, p := range doc.Node(Body).Text.Paragraphs() {
		for _, o := range p {
			for range o.Len() {
				if v := o.Attrs[By]; v != "" {
					gotBy.WriteString(v)
				} else {
					gotBy.WriteByte('.')
				}
				if v := o.Attrs["c.t1"]; v != "" {
					gotAnchor.WriteString(v)
				} else {
					gotAnchor.WriteByte('.')
				}
			}
		}
	}
	if gotBy.String() != ".112222..." {
		t.Errorf("by map = %q, want %q", gotBy.String(), ".112222...")
	}
	if gotAnchor.String() != "..1111...." {
		t.Errorf("anchor map = %q, want %q", gotAnchor.String(), "..1111....")
	}
}

func TestIsThread(t *testing.T) {
	doc := newTextTree(t, "hello")
	if err := doc.Apply(ot.Edit{
		{Op: ot.OpNew, ID: "t1", Type: Thread, Key: "V"},
		{Op: ot.OpNew, ID: "m1", Type: Msg, Parent: "t1", Key: "V"},
	}); err != nil {
		t.Fatal(err)
	}

	if !isThread(doc, nil, "t1") {
		t.Error("existing thread should be true")
	}
	for _, id := range []string{"", "bad id", strings.Repeat("a", maxID+1), Body, "m1", "missing"} {
		if isThread(doc, nil, id) {
			t.Errorf("isThread(%q) = true, want false", id)
		}
	}
	if !isThread(doc, ot.Edit{{Op: ot.OpNew, ID: "t2", Type: Thread, Key: "W"}}, "t2") {
		t.Error("root thread created in edit should be true")
	}
	if isThread(doc, ot.Edit{{Op: ot.OpNew, ID: "t2", Type: Thread, Parent: "t1", Key: "W"}}, "t2") {
		t.Error("nested thread created in edit should be false")
	}
	if isThread(doc, ot.Edit{{Op: ot.OpNew, ID: "t2", Type: Msg, Parent: "t1", Key: "W"}}, "t2") {
		t.Error("msg created in edit should be false")
	}
	if isThread(doc, ot.Edit{{Op: ot.OpSet, ID: "t2", Attrs: ot.Values{"done": json.RawMessage("true")}}}, "t2") {
		t.Error("OpSet on missing id should be false")
	}
}

func TestReadMetaMalformedAndOutOfBounds(t *testing.T) {
	// Empty, null, corrupted JSON, and missing Body
	doc := newTextTree(t, "hello")
	n := &note{}
	if err := n.ReadMeta(doc, nil); err != nil || !n.kept {
		t.Fatalf("ReadMeta(nil) = %v, kept=%v", err, n.kept)
	}
	if err := n.ReadMeta(doc, []byte("null")); err != nil {
		t.Fatalf("ReadMeta(null) = %v", err)
	}
	for _, bad := range []string{"{broken", "[1,2,3]", `{"threads":"not-an-array"}`} {
		if err := n.ReadMeta(doc, []byte(bad)); err == nil {
			t.Errorf("ReadMeta(%q) = nil, want error", bad)
		}
	}
	emptyTree, err := ot.NewTree(nil)
	if err != nil {
		t.Fatal(err)
	}
	if err := n.ReadMeta(emptyTree, []byte(`{"text":"a","by":[{"f":0,"t":1,"b":"1"}]}`)); err != nil {
		t.Fatalf("ReadMeta without Body = %v", err)
	}

	// Adversarial metaNote with out-of-bounds indices, surrogate splits, invalid/duplicate IDs, oversized fields
	doc = newTextTree(t, "😀 hello world")
	meta := metaNote{
		Text: "😀 hello world\n",
		By: []metaRun{
			{-10, 3, "1"},
			{5, 2, "1"},
			{3, 3, "1"},
			{0, 9999, "1"},
			{100, 200, "1"},
			{math.MinInt, math.MaxInt, "1"},
			{1, 5, "1"}, // splits surrogate pair at 1
			{0, 5, ""},  // empty author
			{0, 5, strings.Repeat("u", maxName+1)},
			{3, 8, "alice"}, // valid: "hello"
		},
		Threads: []metaThread{
			{ID: "", Ranges: [][2]int{{3, 8}}},
			{ID: "bad id", Ranges: [][2]int{{3, 8}}},
			{ID: "t\n1", Ranges: [][2]int{{3, 8}}},
			{ID: "té", Ranges: [][2]int{{3, 8}}},
			{ID: strings.Repeat("t", maxID+1), Ranges: [][2]int{{3, 8}}},
			{ID: Body, Ranges: [][2]int{{3, 8}}}, // collides with body node
			{
				ID:   "t1",
				Done: true,
				Ranges: [][2]int{
					{-5, 2},
					{10, 4},
					{4, 4},
					{0, 5000},
					{math.MinInt, 1},
					{0, math.MaxInt},
					{1, 4},  // surrogate split at 1
					{3, 8},  // valid: "hello"
					{9, 14}, // valid: "world"
				},
				Msgs: []metaMessage{
					{ID: "", By: "1", Name: "A", Text: "empty id"},
					{ID: "bad msg", By: "1", Name: "A", Text: "bad id"},
					{ID: Body, By: "1", Name: "A", Text: "collides body"},
					{ID: "t1", By: "1", Name: "A", Text: "collides thread"},
					{ID: "m_long_by", By: strings.Repeat("b", maxName+1), Name: "A", Text: "long by"},
					{
						ID:   "m1",
						By:   "alice",
						Name: strings.Repeat("é", maxName),
						At:   123,
						Text: strings.Repeat("😀", maxMessage/4+10),
					},
					{ID: "m1", By: "bob", Name: "Dup", Text: "duplicate msg"},
				},
			},
			{ID: "t1", Msgs: []metaMessage{{ID: "m_dup_thread", By: "2", Text: "dup thread"}}},
			{
				ID: "t2",
				Msgs: []metaMessage{
					{ID: "m1", By: "bob", Name: "Bob", Text: "cross-thread dup"},
					{ID: "m2", By: "bob", Name: "Bob", Text: "valid"},
				},
			},
		},
	}
	raw, err := json.Marshal(meta)
	if err != nil {
		t.Fatal(err)
	}
	if err := (&note{}).ReadMeta(doc, raw); err != nil {
		t.Fatalf("ReadMeta(adversarial) = %v", err)
	}

	// Only t1 and t2 should exist as threads
	var threadIDs []string
	for _, ch := range doc.Children("") {
		if ch.Type == Thread {
			threadIDs = append(threadIDs, ch.ID)
		}
	}
	if !slices.Equal(threadIDs, []string{"t1", "t2"}) {
		t.Fatalf("threads = %v, want [t1 t2]", threadIDs)
	}

	// t1 has only m1, with truncated valid UTF-8 Name and Text
	t1Msgs := doc.Children("t1")
	if len(t1Msgs) != 1 || t1Msgs[0].ID != "m1" {
		t.Fatalf("t1 msgs = %v, want [m1]", t1Msgs)
	}
	if got := str(t1Msgs[0], "name"); len(got) > maxName || !utf8.ValidString(got) || len(got) == 0 {
		t.Errorf("m1 name len=%d valid=%v", len(got), utf8.ValidString(got))
	}
	if got := str(t1Msgs[0], "text"); len(got) > maxMessage || !utf8.ValidString(got) || len(got) == 0 {
		t.Errorf("m1 text len=%d valid=%v", len(got), utf8.ValidString(got))
	}

	// t2 has only m2 (m1 was skipped as cross-thread duplicate)
	t2Msgs := doc.Children("t2")
	if len(t2Msgs) != 1 || t2Msgs[0].ID != "m2" {
		t.Fatalf("t2 msgs = %v, want [m2]", t2Msgs)
	}

	// Round-trip EncodeMeta verifies only valid spans were painted
	enc, err := (&note{}).EncodeMeta(doc)
	if err != nil {
		t.Fatalf("EncodeMeta = %v", err)
	}
	var out metaNote
	if err := json.Unmarshal(enc, &out); err != nil {
		t.Fatal(err)
	}
	if len(out.By) != 1 || out.By[0] != (metaRun{3, 8, "alice"}) {
		t.Errorf("encoded By = %+v, want [{3 8 alice}]", out.By)
	}
	if len(out.Threads) != 2 || !slices.Equal(out.Threads[0].Ranges, [][2]int{{3, 8}, {9, 14}}) {
		t.Errorf("encoded threads = %+v", out.Threads)
	}
}

func TestReadMetaCapsExcessiveCounts(t *testing.T) {
	body := strings.Repeat("a ", maxAnchors+40)
	doc := newTextTree(t, body)
	text := textOf(doc)

	meta := metaNote{Text: text}
	for i := range maxAnchors + 500 {
		meta.By = append(meta.By, metaRun{0, 1, fmt.Sprintf("u%d", i)})
	}
	for i := range maxThreads + 25 {
		th := metaThread{ID: fmt.Sprintf("t%d", i)}
		if i == 0 {
			for j := range maxMessages + 25 {
				th.Msgs = append(th.Msgs, metaMessage{
					ID:   fmt.Sprintf("m%d", j),
					By:   "1",
					Name: "Alice",
					Text: "hi",
				})
			}
			for j := range maxAnchors + 25 {
				th.Ranges = append(th.Ranges, [2]int{j * 2, j*2 + 1})
			}
		}
		meta.Threads = append(meta.Threads, th)
	}
	raw, err := json.Marshal(meta)
	if err != nil {
		t.Fatal(err)
	}
	if err := (&note{}).ReadMeta(doc, raw); err != nil {
		t.Fatalf("ReadMeta excessive = %v", err)
	}

	threads := 0
	for _, ch := range doc.Children("") {
		if ch.Type == Thread {
			threads++
		}
	}
	if threads != maxThreads {
		t.Errorf("threads = %d, want %d", threads, maxThreads)
	}
	if got := len(doc.Children("t0")); got != maxMessages {
		t.Errorf("t0 msgs = %d, want %d", got, maxMessages)
	}

	enc, err := (&note{}).EncodeMeta(doc)
	if err != nil {
		t.Fatal(err)
	}
	var out metaNote
	if err := json.Unmarshal(enc, &out); err != nil {
		t.Fatal(err)
	}
	if got := len(out.Threads[0].Ranges); got != maxAnchors {
		t.Errorf("t0 anchors = %d, want %d", got, maxAnchors)
	}
}

func TestReadMetaMultiZoneReconciliation(t *testing.T) {
	// Original text:
	// "Head 😀 keep. Move me and replace old. Gone! Tail end."
	oldText := "Head 😀 keep. Move me and replace old. Gone! Tail end."
	doc := newTextTree(t, oldText)
	fullOld := textOf(doc)
	idx := func(sub string) (int, int) {
		i := strings.Index(fullOld, sub)
		if i < 0 {
			t.Fatalf("missing %q", sub)
		}
		start := len(u16(fullOld[:i]))
		return start, start + len(u16(sub))
	}

	h0, h1 := idx("Head 😀")
	m0, m1 := idx("Move me")
	r0, r1 := idx("replace old")
	g0, g1 := idx("Gone!")
	t0, t1 := idx("Tail end")
	// Author run spanning from "keep." across the edit into "Tail"
	s0, _ := idx("keep.")
	_, s1 := idx("Tail")

	meta := metaNote{
		Text: fullOld,
		By:   []metaRun{{s0, s1, "1"}},
		Threads: []metaThread{
			{ID: "t_prefix", Ranges: [][2]int{{h0, h1}}, Msgs: []metaMessage{{ID: "mp", By: "1", Text: "prefix"}}},
			{ID: "t_moved", Ranges: [][2]int{{m0, m1}}, Msgs: []metaMessage{{ID: "mm", By: "1", Text: "moved"}}},
			{ID: "t_replaced", Ranges: [][2]int{{r0, r1}}, Msgs: []metaMessage{{ID: "mr", By: "1", Text: "replaced"}}},
			{ID: "t_deleted", Ranges: [][2]int{{g0, g1}}, Msgs: []metaMessage{{ID: "md", By: "1", Text: "deleted"}}},
			{ID: "t_suffix", Ranges: [][2]int{{t0, t1}}, Msgs: []metaMessage{{ID: "ms", By: "1", Text: "suffix"}}},
			{ID: "t_multi", Ranges: [][2]int{{h0, h1}, {t0, t1}}, Msgs: []metaMessage{{ID: "mx", By: "1", Text: "multi"}}},
		},
	}
	raw, err := json.Marshal(meta)
	if err != nil {
		t.Fatal(err)
	}

	// Out-of-band edit: middle rewritten ("Move me" relocated, "replace old" and "Gone!" changed/removed)
	newText := "Head 😀 keep. Inserted text then Move me here. Tail end."
	doc2 := newTextTree(t, newText)
	if err := (&note{}).ReadMeta(doc2, raw); err != nil {
		t.Fatalf("ReadMeta reconcile = %v", err)
	}

	enc, err := (&note{}).EncodeMeta(doc2)
	if err != nil {
		t.Fatal(err)
	}
	var out metaNote
	if err := json.Unmarshal(enc, &out); err != nil {
		t.Fatal(err)
	}
	cur16 := u16(out.Text)
	slice16 := func(r [2]int) string {
		return string(utf16.Decode(cur16[r[0]:r[1]]))
	}

	// Author run spanning the changed region splits into two surviving runs (prefix & suffix)
	if len(out.By) != 2 {
		t.Fatalf("By runs = %+v, want 2 split runs", out.By)
	}
	if got := slice16([2]int{out.By[0].From, out.By[0].To}); !strings.HasPrefix(got, "keep.") {
		t.Errorf("first By run = %q, want prefix starting with keep.", got)
	}
	if got := slice16([2]int{out.By[1].From, out.By[1].To}); !strings.HasSuffix(got, "Tail") {
		t.Errorf("second By run = %q, want suffix ending with Tail", got)
	}

	byID := map[string]metaThread{}
	for _, th := range out.Threads {
		byID[th.ID] = th
	}
	if got := slice16(byID["t_prefix"].Ranges[0]); got != "Head 😀" {
		t.Errorf("t_prefix = %q, want %q", got, "Head 😀")
	}
	if got := slice16(byID["t_moved"].Ranges[0]); got != "Move me" {
		t.Errorf("t_moved = %q, want %q", got, "Move me")
	}
	if len(byID["t_replaced"].Ranges) != 1 || !strings.Contains(slice16(byID["t_replaced"].Ranges[0]), "Inserted text") {
		t.Errorf("t_replaced = %+v", byID["t_replaced"].Ranges)
	}
	if got := slice16(byID["t_suffix"].Ranges[0]); got != "Tail end" {
		t.Errorf("t_suffix = %q, want %q", got, "Tail end")
	}
	if rs := byID["t_multi"].Ranges; len(rs) != 2 || slice16(rs[0]) != "Head 😀" || slice16(rs[1]) != "Tail end" {
		t.Errorf("t_multi = %+v", rs)
	}

	// Pure deletion case: deleted passage leaves thread node without any range
	delDoc := newTextTree(t, "Head 😀 keep. Tail end.")
	if err := (&note{}).ReadMeta(delDoc, raw); err != nil {
		t.Fatalf("ReadMeta pure deletion = %v", err)
	}
	delEnc, err := (&note{}).EncodeMeta(delDoc)
	if err != nil {
		t.Fatal(err)
	}
	var delOut metaNote
	if err := json.Unmarshal(delEnc, &delOut); err != nil {
		t.Fatal(err)
	}
	for _, th := range delOut.Threads {
		if th.ID == "t_deleted" && len(th.Ranges) != 0 {
			t.Errorf("t_deleted after pure deletion has ranges %v, want none", th.Ranges)
		}
	}
}

func TestCommentValidationAndErrors(t *testing.T) {
	doc := newTextTree(t, "hello world")
	alice := trame.Peer{ID: "1", Name: "Alice"}
	bob := trame.Peer{ID: "2", Name: "Bob"}
	nameless := trame.Peer{ID: "3", Name: ""}

	if err := doc.Apply(ot.Edit{
		{Op: ot.OpNew, ID: "t1", Type: Thread, Key: "V"},
		{Op: ot.OpNew, ID: "m1", Type: Msg, Parent: "t1", Key: "V", Attrs: ot.Values{
			By: quote("1"), "name": quote("Alice"), "text": quote("hi"),
		}},
		{Op: ot.OpNew, ID: "t2", Type: Thread, Key: "W"},
		{Op: ot.OpNew, ID: "m2", Type: Msg, Parent: "t2", Key: "V", Attrs: ot.Values{
			By: quote("1"), "name": quote("Alice"), "text": quote("a"),
		}},
		{Op: ot.OpNew, ID: "m3", Type: Msg, Parent: "t2", Key: "W", Attrs: ot.Values{
			By: quote("2"), "name": quote("Bob"), "text": quote("b"),
		}},
	}); err != nil {
		t.Fatal(err)
	}

	validMsgAttrs := ot.Values{By: quote("1"), "name": quote("Alice"), "text": quote("ok")}
	bad := []struct {
		name string
		peer trame.Peer
		edit ot.Edit
		c    ot.Change
	}{
		{"new existing", alice, nil, ot.Change{Op: ot.OpNew, ID: "t1", Type: Thread, Key: "X"}},
		{"new invalid id", alice, nil, ot.Change{Op: ot.OpNew, ID: "bad id", Type: Thread, Key: "X"}},
		{"new thread with parent", alice, nil, ot.Change{Op: ot.OpNew, ID: "t3", Type: Thread, Parent: "t1", Key: "X"}},
		{"new thread with attrs", alice, nil, ot.Change{Op: ot.OpNew, ID: "t3", Type: Thread, Key: "X", Attrs: ot.Values{"done": json.RawMessage("true")}}},
		{"new thread with text", alice, nil, ot.Change{Op: ot.OpNew, ID: "t3", Type: Thread, Key: "X", Text: ot.Delta{{Insert: "\n"}}}},
		{"new thread with cells", alice, nil, ot.Change{Op: ot.OpNew, ID: "t3", Type: Thread, Key: "X", Cells: []ot.Cell{}}},
		{"new unknown type", alice, nil, ot.Change{Op: ot.OpNew, ID: "x1", Type: "other", Key: "X"}},
		{"new msg missing parent", alice, nil, ot.Change{Op: ot.OpNew, ID: "m4", Type: Msg, Parent: "missing", Key: "X", Attrs: validMsgAttrs}},
		{"new msg parent body", alice, nil, ot.Change{Op: ot.OpNew, ID: "m4", Type: Msg, Parent: Body, Key: "X", Attrs: validMsgAttrs}},
		{"new msg empty text", alice, nil, ot.Change{Op: ot.OpNew, ID: "m4", Type: Msg, Parent: "t1", Key: "X", Attrs: ot.Values{By: quote("1"), "name": quote("Alice"), "text": quote("")}}},
		{"new msg huge text", alice, nil, ot.Change{Op: ot.OpNew, ID: "m4", Type: Msg, Parent: "t1", Key: "X", Attrs: ot.Values{By: quote("1"), "name": quote("Alice"), "text": quote(strings.Repeat("a", maxMessage+1))}}},
		{"new msg wrong name", alice, nil, ot.Change{Op: ot.OpNew, ID: "m4", Type: Msg, Parent: "t1", Key: "X", Attrs: ot.Values{By: quote("1"), "name": quote("Mallory"), "text": quote("hi")}}},
		{"new msg non-string name for nameless peer", nameless, nil, ot.Change{Op: ot.OpNew, ID: "m4", Type: Msg, Parent: "t1", Key: "X", Attrs: ot.Values{By: quote("3"), "name": json.RawMessage("123"), "text": quote("hi")}}},
		{"new msg null name for nameless peer", nameless, nil, ot.Change{Op: ot.OpNew, ID: "m4", Type: Msg, Parent: "t1", Key: "X", Attrs: ot.Values{By: quote("3"), "name": json.RawMessage("null"), "text": quote("hi")}}},
		{"set reorder key", alice, nil, ot.Change{Op: ot.OpSet, ID: "t1", Key: "Z", Attrs: ot.Values{"done": json.RawMessage("true")}}},
		{"set thread done false", alice, nil, ot.Change{Op: ot.OpSet, ID: "t1", Attrs: ot.Values{"done": json.RawMessage("false")}}},
		{"set thread extra attr", alice, nil, ot.Change{Op: ot.OpSet, ID: "t1", Attrs: ot.Values{"done": json.RawMessage("true"), "x": quote("1")}}},
		{"set msg other author", bob, nil, ot.Change{Op: ot.OpSet, ID: "m1", Attrs: ot.Values{"text": quote("steal")}}},
		{"set msg empty text", alice, nil, ot.Change{Op: ot.OpSet, ID: "m1", Attrs: ot.Values{"text": quote("")}}},
		{"set msg non-string text", alice, nil, ot.Change{Op: ot.OpSet, ID: "m1", Attrs: ot.Values{"text": json.RawMessage("42")}}},
		{"set msg huge text", alice, nil, ot.Change{Op: ot.OpSet, ID: "m1", Attrs: ot.Values{"text": quote(strings.Repeat("a", maxMessage+1))}}},
		{"set body", alice, nil, ot.Change{Op: ot.OpSet, ID: Body, Attrs: ot.Values{"done": json.RawMessage("true")}}},
		{"del msg other author", bob, nil, ot.Change{Op: ot.OpDel, ID: "m1"}},
		{"del thread with other msg", alice, nil, ot.Change{Op: ot.OpDel, ID: "t2"}},
		{"del body", alice, nil, ot.Change{Op: ot.OpDel, ID: Body}},
		{"unsupported op", alice, nil, ot.Change{Op: ot.OpIns, ID: "t1", Dim: ot.DimRows, At: 1, N: 1}},
	}
	for _, tc := range bad {
		if err := comment(doc, tc.edit, tc.c, tc.peer); err == nil {
			t.Errorf("%s: got nil, want error", tc.name)
		}
	}

	// Valid operations
	sameEdit := ot.Edit{
		{Op: ot.OpNew, ID: "t3", Type: Thread, Key: "X"},
		{Op: ot.OpNew, ID: "m4", Type: Msg, Parent: "t3", Key: "V", Attrs: validMsgAttrs},
	}
	good := []struct {
		name string
		peer trame.Peer
		edit ot.Edit
		c    ot.Change
	}{
		{"new thread", alice, sameEdit, sameEdit[0]},
		{"new msg in same-edit thread", alice, sameEdit, sameEdit[1]},
		{"new msg nameless peer empty string", nameless, nil, ot.Change{Op: ot.OpNew, ID: "m5", Type: Msg, Parent: "t1", Key: "X", Attrs: ot.Values{By: quote("3"), "name": quote(""), "text": quote("hi")}}},
		{"set thread done true", bob, nil, ot.Change{Op: ot.OpSet, ID: "t1", Attrs: ot.Values{"done": json.RawMessage("true")}}},
		{"set thread done null", bob, nil, ot.Change{Op: ot.OpSet, ID: "t1", Attrs: ot.Values{"done": json.RawMessage("null")}}},
		{"set msg own text", alice, nil, ot.Change{Op: ot.OpSet, ID: "m1", Attrs: ot.Values{"text": quote("edited")}}},
		{"set missing node", bob, nil, ot.Change{Op: ot.OpSet, ID: "gone", Attrs: ot.Values{"done": json.RawMessage("true")}}},
		{"del missing node", bob, nil, ot.Change{Op: ot.OpDel, ID: "gone"}},
		{"del own msg", alice, nil, ot.Change{Op: ot.OpDel, ID: "m1"}},
		{"del own thread", alice, nil, ot.Change{Op: ot.OpDel, ID: "t1"}},
	}
	for _, tc := range good {
		if err := comment(doc, tc.edit, tc.c, tc.peer); err != nil {
			t.Errorf("%s: got %v, want nil", tc.name, err)
		}
	}
}

func TestCommentLimits(t *testing.T) {
	alice := trame.Peer{ID: "1", Name: "Alice"}
	msgAttrs := ot.Values{By: quote("1"), "name": quote("Alice"), "text": quote("hi")}

	t.Run("threads", func(t *testing.T) {
		doc := newTextTree(t, "hello")
		keys := ot.Keys(maxThreads)
		var init ot.Edit
		for i := range maxThreads - 1 {
			init = append(init, ot.Change{Op: ot.OpNew, ID: fmt.Sprintf("t%d", i), Type: Thread, Key: keys[i]})
		}
		if err := doc.Apply(init); err != nil {
			t.Fatal(err)
		}

		// Adding 2 threads in one edit exceeds maxThreads
		two := ot.Edit{
			{Op: ot.OpNew, ID: "tA", Type: Thread, Key: "y"},
			{Op: ot.OpNew, ID: "tB", Type: Thread, Key: "z"},
		}
		if err := comment(doc, two, two[0], alice); err == nil {
			t.Fatal("adding 2 threads at maxThreads-1 should fail")
		}

		// Adding the exact maxThreads-th thread succeeds
		last := ot.Change{Op: ot.OpNew, ID: "tLast", Type: Thread, Key: keys[maxThreads-1]}
		if err := comment(doc, ot.Edit{last}, last, alice); err != nil {
			t.Fatalf("adding thread %d failed: %v", maxThreads, err)
		}
		if err := doc.Apply(ot.Edit{last}); err != nil {
			t.Fatal(err)
		}

		// One more thread is refused
		extra := ot.Change{Op: ot.OpNew, ID: "tOver", Type: Thread, Key: "z"}
		if err := comment(doc, ot.Edit{extra}, extra, alice); err == nil {
			t.Fatal("exceeding maxThreads should fail")
		}
		// Existing operations (adding a message, deleting a thread) still work
		msg := ot.Change{Op: ot.OpNew, ID: "m1", Type: Msg, Parent: "t0", Key: "V", Attrs: msgAttrs}
		if err := comment(doc, ot.Edit{msg}, msg, alice); err != nil {
			t.Fatalf("msg on existing thread at maxThreads failed: %v", err)
		}
		if err := comment(doc, nil, ot.Change{Op: ot.OpDel, ID: "t0"}, alice); err != nil {
			t.Fatalf("del thread at maxThreads failed: %v", err)
		}
	})

	t.Run("messages", func(t *testing.T) {
		doc := newTextTree(t, "hello")
		keys := ot.Keys(maxMessages)
		init := ot.Edit{
			{Op: ot.OpNew, ID: "t1", Type: Thread, Key: "K"},
			{Op: ot.OpNew, ID: "t2", Type: Thread, Key: "f"},
		}
		for i := range maxMessages - 1 {
			init = append(init, ot.Change{Op: ot.OpNew, ID: fmt.Sprintf("m%d", i), Type: Msg, Parent: "t1", Key: keys[i], Attrs: msgAttrs})
		}
		if err := doc.Apply(init); err != nil {
			t.Fatal(err)
		}

		// Adding 2 messages in one edit exceeds maxMessages
		two := ot.Edit{
			{Op: ot.OpNew, ID: "mA", Type: Msg, Parent: "t1", Key: "y", Attrs: msgAttrs},
			{Op: ot.OpNew, ID: "mB", Type: Msg, Parent: "t1", Key: "z", Attrs: msgAttrs},
		}
		if err := comment(doc, two, two[0], alice); err == nil {
			t.Fatal("adding 2 messages at maxMessages-1 should fail")
		}

		// Exact maxMessages-th message succeeds
		last := ot.Change{Op: ot.OpNew, ID: "mLast", Type: Msg, Parent: "t1", Key: keys[maxMessages-1], Attrs: msgAttrs}
		if err := comment(doc, ot.Edit{last}, last, alice); err != nil {
			t.Fatalf("adding message %d failed: %v", maxMessages, err)
		}
		if err := doc.Apply(ot.Edit{last}); err != nil {
			t.Fatal(err)
		}

		// Exceeding maxMessages in t1 is refused, but t2 still accepts messages
		over := ot.Change{Op: ot.OpNew, ID: "mOver", Type: Msg, Parent: "t1", Key: "z", Attrs: msgAttrs}
		if err := comment(doc, ot.Edit{over}, over, alice); err == nil {
			t.Fatal("exceeding maxMessages in t1 should fail")
		}
		other := ot.Change{Op: ot.OpNew, ID: "mOther", Type: Msg, Parent: "t2", Key: "V", Attrs: msgAttrs}
		if err := comment(doc, ot.Edit{other}, other, alice); err != nil {
			t.Fatalf("message in t2 failed: %v", err)
		}
	})

	t.Run("anchors", func(t *testing.T) {
		doc := newTextTree(t, strings.Repeat("a ", maxAnchors+10))
		makeDisjoint := func(id string, n int) ot.Delta {
			var d ot.Delta
			for range n {
				d = append(d, ot.Op{Retain: 1, Attrs: ot.Attrs{anchor + id: "1"}}, ot.Op{Retain: 1})
			}
			return d
		}

		// Exactly maxAnchors disjoint anchors in one edit succeeds
		th := ot.Change{Op: ot.OpNew, ID: "t1", Type: Thread, Key: "V"}
		eOK := ot.Edit{{Op: ot.OpTxt, ID: Body, Text: makeDisjoint("t1", maxAnchors)}, th}
		if err := comment(doc, eOK, th, alice); err != nil {
			t.Fatalf("maxAnchors disjoint anchors failed: %v", err)
		}

		// maxAnchors + 1 disjoint anchors fails
		eTooMany := ot.Edit{{Op: ot.OpTxt, ID: Body, Text: makeDisjoint("t1", maxAnchors+1)}, th}
		if err := comment(doc, eTooMany, th, alice); err == nil {
			t.Fatal("maxAnchors+1 disjoint anchors should fail")
		}

		// Contiguous anchor ops count as 1 anchor run
		var contig ot.Delta
		for range maxAnchors + 5 {
			contig = append(contig, ot.Op{Retain: 1, Attrs: ot.Attrs{anchor + "t1": "1"}})
		}
		if err := comment(doc, ot.Edit{{Op: ot.OpTxt, ID: Body, Text: contig}, th}, th, alice); err != nil {
			t.Fatalf("contiguous anchor ops failed: %v", err)
		}

		// Apply t1 with maxAnchors anchors, then verify existing + added is enforced
		if err := doc.Apply(eOK); err != nil {
			t.Fatal(err)
		}
		msg := ot.Change{Op: ot.OpNew, ID: "m1", Type: Msg, Parent: "t1", Key: "V", Attrs: msgAttrs}
		if err := comment(doc, ot.Edit{msg}, msg, alice); err != nil {
			t.Fatalf("msg without new anchors should succeed: %v", err)
		}
		eAddOne := ot.Edit{
			{Op: ot.OpTxt, ID: Body, Text: ot.Delta{{Retain: 2 * maxAnchors}, {Retain: 1, Attrs: ot.Attrs{anchor + "t1": "1"}}}},
			msg,
		}
		if err := comment(doc, eAddOne, msg, alice); err == nil {
			t.Fatal("adding 1 anchor to thread already at maxAnchors should fail")
		}

		// Clearing anchors while deleting thread is allowed
		var clearDelta ot.Delta
		for range maxAnchors {
			clearDelta = append(clearDelta, ot.Op{Retain: 1, Attrs: ot.Attrs{anchor + "t1": ""}}, ot.Op{Retain: 1})
		}
		del := ot.Change{Op: ot.OpDel, ID: "t1"}
		if err := comment(doc, ot.Edit{{Op: ot.OpTxt, ID: Body, Text: clearDelta}, del}, del, alice); err != nil {
			t.Fatalf("deleting thread while clearing anchors failed: %v", err)
		}

		// Existing orphaned anchors exceeding maxAnchors block creating that thread
		docOrphan := newTextTree(t, strings.Repeat("a ", maxAnchors+10))
		if err := docOrphan.Apply(ot.Edit{{Op: ot.OpTxt, ID: Body, Text: makeDisjoint("t9", maxAnchors+1)}}); err != nil {
			t.Fatal(err)
		}
		th9 := ot.Change{Op: ot.OpNew, ID: "t9", Type: Thread, Key: "V"}
		if err := comment(docOrphan, ot.Edit{th9}, th9, alice); err == nil {
			t.Fatal("creating thread with >maxAnchors existing anchors should fail")
		}

		// Exceeding maxThreads distinct anchor keys in one edit is refused
		attrs := ot.Attrs{}
		for i := range maxThreads + 1 {
			attrs[fmt.Sprintf("c.x%d", i)] = "1"
		}
		eWide := ot.Edit{{Op: ot.OpTxt, ID: Body, Text: ot.Delta{{Retain: 1, Attrs: attrs}}}, th}
		if err := comment(newTextTree(t, "hello"), eWide, th, alice); err == nil {
			t.Fatal("edit with >maxThreads distinct anchor keys should fail")
		}
	})

	t.Run("hub end-to-end", func(t *testing.T) {
		store := trametest.NewStore()
		store.Data["n.md"] = []byte(strings.Repeat("a ", maxAnchors+5))
		meta := metaNote{Text: strings.Repeat("a ", maxAnchors+5) + "\n"}
		for i := range maxThreads {
			th := metaThread{ID: fmt.Sprintf("t%d", i)}
			if i == 0 {
				for j := range maxMessages {
					th.Msgs = append(th.Msgs, metaMessage{ID: fmt.Sprintf("m%d", j), By: "1", Name: "Alice", Text: "x"})
				}
			}
			meta.Threads = append(meta.Threads, th)
		}
		raw, err := json.Marshal(meta)
		if err != nil {
			t.Fatal(err)
		}
		store.Meta["n.md"] = raw

		h := NewHub(store, fast)
		aliceCli, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Name: "Alice", Client: "a"})

		// Thread over maxThreads -> nack
		aliceCli.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"new","id":"tOver","t":"thread","k":"z"}]}`)
		aliceCli.Expect("nack")

		// Message over maxMessages in t0 -> nack
		aliceCli.Send(`{"t":"op","n":2,"v":0,"d":[{"o":"new","id":"mOver","t":"msg","p":"t0","k":"z","a":{"by":"1","name":"Alice","text":"no"}}]}`)
		aliceCli.Expect("nack")

		// Anchors over maxAnchors on OpSet -> nack
		var ops []ot.Op
		for range maxAnchors + 1 {
			ops = append(ops, ot.Op{Retain: 1, Attrs: ot.Attrs{"c.t1": "1"}}, ot.Op{Retain: 1})
		}
		dJSON, err := json.Marshal(ot.Edit{
			{Op: ot.OpTxt, ID: Body, Text: ops},
			{Op: ot.OpSet, ID: "t1", Attrs: ot.Values{"done": json.RawMessage("true")}},
		})
		if err != nil {
			t.Fatal(err)
		}
		aliceCli.Send(`{"t":"op","n":3,"v":0,"d":` + string(dJSON) + `}`)
		aliceCli.Expect("nack")
	})
}

func TestConcurrentCommentsAndMetaRoundTrip(t *testing.T) {
	store := trametest.NewStore()
	store.Data["n.md"] = []byte("Alpha Beta Gamma")
	h := NewHub(store, fast)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Name: "Alice", Client: "a"})
	bob, _, _ := join(t, h, "n.md", trame.Peer{ID: "2", Name: "Bob", Client: "b"})
	alice.Expect("join")

	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":5,"a":{"c.ta":"1"}}]},{"o":"new","id":"ta","t":"thread","k":"K"},{"o":"new","id":"ma","t":"msg","p":"ta","k":"V","a":{"by":"1","name":"Alice","text":"A"}}]}`)
	bob.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":11},{"r":5,"a":{"c.tb":"1"}}]},{"o":"new","id":"tb","t":"thread","k":"f"},{"o":"new","id":"mb","t":"msg","p":"tb","k":"V","a":{"by":"2","name":"Bob","text":"B"}}]}`)

	// Wait until both concurrent ops (and their server date follow-ups, v=4) are saved
	var aliceAck, bobAck, saved bool
	for !(aliceAck && bobAck && saved) {
		if !aliceAck || !saved {
			f := alice.Next()
			if f.T == "ack" {
				aliceAck = true
			}
			if f.T == "saved" && f.V >= 4 {
				saved = true
			}
		}
		if !bobAck {
			if f := bob.Next(); f.T == "ack" {
				bobAck = true
			}
		}
	}
	alice.Leave()
	bob.Leave()

	raw, err := store.LoadMeta(t.Context(), "n.md")
	if err != nil {
		t.Fatal(err)
	}
	var m metaNote
	if err := json.Unmarshal(raw, &m); err != nil {
		t.Fatal(err)
	}
	if len(m.Threads) != 2 {
		t.Fatalf("threads = %+v, want 2", m.Threads)
	}

	charlie, _, doc := join(t, h, "n.md", trame.Peer{ID: "3", Name: "Charlie", Client: "c"})
	for _, want := range []string{`"id":"ta"`, `"id":"tb"`, `"c.ta":"1"`, `"c.tb":"1"`} {
		if !strings.Contains(string(doc.D), want) {
			t.Fatalf("reopened without %s: %s", want, doc.D)
		}
	}
	charlie.Quiet()
}
