module vforge

// NodeKind is the kind of a grammar expression.
pub enum NodeKind {
	lit
	ref
	alt
	seq
	repeat
	opt
}

// Node is one expression of an EBNF grammar. Recursion is through items,
// which is a slice, so the struct stays finite.
pub struct Node {
pub mut:
	kind  NodeKind
	text  string
	name  string
	items []Node
	min   int
	max   int
}

// Grammar is a set of named rules.
pub struct Grammar {
pub mut:
	rules map[string]Node
	order []string
}

enum TokKind {
	ident
	lit
	eq
	semi
	pipe
	lbrace
	rbrace
	lbracket
	rbracket
	lparen
	rparen
	star
	plus
	question
	eof
}

struct Tok {
	kind TokKind
	text string
}

fn is_ident_start(c u8) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || c == `_`
}

fn is_ident_char(c u8) bool {
	return is_ident_start(c) || (c >= `0` && c <= `9`) || c == `-`
}

fn lex_grammar(src string) ![]Tok {
	mut toks := []Tok{}
	mut i := 0
	for i < src.len {
		c := src[i]
		if c == ` ` || c == `\t` || c == `\n` || c == `\r` {
			i++
			continue
		}
		if c == `#` || (c == `/` && i + 1 < src.len && src[i + 1] == `/`) {
			for i < src.len && src[i] != `\n` {
				i++
			}
			continue
		}
		if c == `"` || c == `'` {
			quote := c
			i++
			mut text := []u8{}
			for i < src.len && src[i] != quote {
				if src[i] == `\\` && i + 1 < src.len {
					i++
					esc := src[i]
					match esc {
						`n` { text << `\n` }
						`t` { text << `\t` }
						`r` { text << `\r` }
						else { text << esc }
					}
					i++
				} else {
					text << src[i]
					i++
				}
			}
			if i >= src.len {
				return error('unterminated string literal')
			}
			i++
			toks << Tok{
				kind: .lit
				text: text.bytestr()
			}
			continue
		}
		if is_ident_start(c) {
			start := i
			for i < src.len && is_ident_char(src[i]) {
				i++
			}
			toks << Tok{
				kind: .ident
				text: src[start..i]
			}
			continue
		}
		kind := match c {
			`=` { TokKind.eq }
			`;` { TokKind.semi }
			`|` { TokKind.pipe }
			`{` { TokKind.lbrace }
			`}` { TokKind.rbrace }
			`[` { TokKind.lbracket }
			`]` { TokKind.rbracket }
			`(` { TokKind.lparen }
			`)` { TokKind.rparen }
			`*` { TokKind.star }
			`+` { TokKind.plus }
			`?` { TokKind.question }
			else { return error('unexpected character: ${c.ascii_str()}') }
		}
		toks << Tok{
			kind: kind
			text: c.ascii_str()
		}
		i++
	}
	toks << Tok{
		kind: .eof
	}
	return toks
}

struct GrammarParser {
mut:
	toks []Tok
	pos  int
}

fn (mut p GrammarParser) peek() Tok {
	return p.toks[p.pos]
}

fn (mut p GrammarParser) next() Tok {
	t := p.toks[p.pos]
	if p.pos < p.toks.len - 1 {
		p.pos++
	}
	return t
}

fn (mut p GrammarParser) expect(kind TokKind) !Tok {
	t := p.next()
	if t.kind != kind {
		return error('expected ${kind}, got ${t.kind}')
	}
	return t
}

// parse_grammar parses EBNF: rules, alternatives, sequences, literals,
// references, grouping, [ optional ], { repetition } and the * + ? postfixes.
pub fn parse_grammar(src string) !Grammar {
	toks := lex_grammar(src)!
	mut p := GrammarParser{
		toks: toks
	}
	mut g := Grammar{
		rules: map[string]Node{}
	}
	for p.peek().kind != .eof {
		name := p.expect(.ident)!.text
		p.expect(.eq)!
		node := p.parse_expr()!
		if p.peek().kind == .semi {
			p.next()
		}
		g.rules[name] = node
		g.order << name
	}
	if g.rules.len == 0 {
		return error('grammar has no rules')
	}
	return g
}

fn (mut p GrammarParser) parse_expr() !Node {
	mut options := []Node{}
	options << p.parse_seq()!
	for p.peek().kind == .pipe {
		p.next()
		options << p.parse_seq()!
	}
	if options.len == 1 {
		return options[0]
	}
	return Node{
		kind:  .alt
		items: options
	}
}

fn (mut p GrammarParser) parse_seq() !Node {
	mut items := []Node{}
	for {
		k := p.peek().kind
		if k == .ident || k == .lit || k == .lparen || k == .lbracket || k == .lbrace {
			items << p.parse_term()!
		} else {
			break
		}
	}
	if items.len == 0 {
		return error('empty sequence in grammar')
	}
	if items.len == 1 {
		return items[0]
	}
	return Node{
		kind:  .seq
		items: items
	}
}

fn (mut p GrammarParser) parse_term() !Node {
	mut node := p.parse_atom()!
	for {
		match p.peek().kind {
			.star {
				p.next()
				node = Node{
					kind:  .repeat
					items: [node]
					min:   0
					max:   0
				}
			}
			.plus {
				p.next()
				node = Node{
					kind:  .repeat
					items: [node]
					min:   1
					max:   0
				}
			}
			.question {
				p.next()
				node = Node{
					kind:  .opt
					items: [node]
				}
			}
			else {
				break
			}
		}
	}
	return node
}

fn (mut p GrammarParser) parse_atom() !Node {
	t := p.next()
	match t.kind {
		.ident {
			return Node{
				kind: .ref
				name: t.text
			}
		}
		.lit {
			return Node{
				kind: .lit
				text: t.text
			}
		}
		.lparen {
			n := p.parse_expr()!
			p.expect(.rparen)!
			return n
		}
		.lbracket {
			n := p.parse_expr()!
			p.expect(.rbracket)!
			return Node{
				kind:  .opt
				items: [n]
			}
		}
		.lbrace {
			n := p.parse_expr()!
			p.expect(.rbrace)!
			return Node{
				kind:  .repeat
				items: [n]
				min:   0
				max:   0
			}
		}
		else {
			return error('unexpected token in grammar: ${t.kind}')
		}
	}
}

// generate expands a rule into bytes, bounded by max_depth and max_len.
pub fn (g Grammar) generate(mut rng Rng, rule string, max_depth int, max_len int) ![]u8 {
	root := g.rules[rule] or { return error('unknown rule: ${rule}') }
	mut out := []u8{}
	expand_node(root, g, mut rng, 0, max_depth, max_len, mut out)
	return out
}

fn expand_node(node Node, g Grammar, mut rng Rng, depth int, max_depth int, max_len int, mut out []u8) {
	if out.len >= max_len {
		return
	}
	match node.kind {
		.lit {
			out << node.text.bytes()
		}
		.ref {
			if depth >= max_depth {
				return
			}
			if rule := g.rules[node.name] {
				expand_node(rule, g, mut rng, depth + 1, max_depth, max_len, mut out)
			}
		}
		.alt {
			if node.items.len == 0 {
				return
			}
			idx := rng.below(node.items.len)
			expand_node(node.items[idx], g, mut rng, depth, max_depth, max_len, mut out)
		}
		.seq {
			for item in node.items {
				if out.len >= max_len {
					return
				}
				expand_node(item, g, mut rng, depth, max_depth, max_len, mut out)
			}
		}
		.repeat {
			if node.items.len == 0 {
				return
			}
			lo := node.min
			hi := if node.max > 0 { node.max } else { lo + 4 }
			n := lo + rng.below(hi - lo + 1)
			for _ in 0 .. n {
				if out.len >= max_len {
					return
				}
				expand_node(node.items[0], g, mut rng, depth, max_depth, max_len, mut out)
			}
		}
		.opt {
			if node.items.len == 0 {
				return
			}
			if rng.below(2) == 0 {
				expand_node(node.items[0], g, mut rng, depth, max_depth, max_len, mut out)
			}
		}
	}
}
