NODE_KIND_LINK_OPENER :: #run register_node_type();

Link_Opener_Node :: struct {
    #as using base: Node;
    type = .INLINE;
    kind = NODE_KIND_LINK_OPENER;

    bottom:   *Delimiter;
    pos:      s64;
    is_image: bool;
}

parse_link :: (scanner: *Inline_Scanner, parser: *Parser) -> *Node {
    closer_pos := scanner.pos;
    char := peek(scanner);
    advance(scanner);

    if char == {
    case #char "!";
        if !match(scanner, #char "[") {
            return make_node(Text_Node, scanner.line_num, scanner.col - 1, end_column = scanner.col, first_line = "!",, parser.allocator);
        }

        return push_link_opener(parser, scanner, scanner.col - 2, scanner.col, true);
    case #char "[";
        return push_link_opener(parser, scanner, scanner.col - 1, scanner.col, false);
    case #char "]";
        if !parser.link_opener_stack.count {
            return make_node(Text_Node, scanner.line_num, scanner.col - 1, end_column = scanner.col, first_line = "]",, parser.allocator);
        }

        opener := pop(*parser.link_opener_stack);

        node := try(finish_inline_link(scanner, parser, opener));
        if node return node;

        node = try(finish_reference_link(scanner, parser, opener, closer_pos, scanner.col));
        if node return node;

        // No link formed — opener is "dead", demote it back to plain text.
        text := New(Text_Node,, parser.allocator);
        text.base = opener.base;
        text.kind = NODE_KIND_TEXT;
        replace_child(opener, text);

        return make_node(Text_Node, scanner.line_num, scanner.col - 1, end_column = scanner.col, first_line = "]",, parser.allocator);
    }

    return null;
}

push_link_opener :: (parser: *Parser, scanner: *Inline_Scanner, start_column: s64, end_column: s64, is_image: bool) -> *Node {
    node := make_node(Link_Opener_Node, scanner.line_num, start_column, end_column = end_column,, parser.allocator);
    node.bottom = parser.last_delimiter;
    node.pos = scanner.pos;
    node.is_image = is_image;

    array_add(*node.lines, ifx is_image then "![" else "[");

    array_add(*parser.link_opener_stack, node);

    return node;
}

finalize_link :: (block: *Node, scanner: *Inline_Scanner, parser: *Parser) {
    for opener: parser.link_opener_stack {
        text := New(Text_Node,, parser.allocator);
        text.base = opener.base;
        text.kind = NODE_KIND_TEXT;
        replace_child(opener, text);
    }
    array_reset_keeping_memory(*parser.link_opener_stack);
}

scan_inline_link :: (scanner: *Inline_Scanner) -> (url := "", title := "", ok := false) {
    if !match(scanner, #char "(") return;

    while match_if(scanner, is_space) {}

    url, url_ok := try(scan_link_url(scanner));
    if !url_ok return;

    while match_if(scanner, is_space) {}
    if at_end(scanner) return;

    title, title_ok := try(scan_link_title(scanner));

    while match_if(scanner, is_space) {}
    if !match(scanner, #char ")") return;

    return url, title, true;
}

scan_link_url :: (using scanner: *Inline_Scanner) -> (url := "", ok := false) {
    if match(scanner, #char "<") {
        start := pos;

        while !at_end(scanner) {
            if match(scanner, #char ">") {
                return slice(source, start, pos - start - 1), true;
            }

            if match(scanner, #char "\\") {
                advance(scanner, 2);
                continue;
            }

            if peek(scanner) == #char "<" || peek(scanner) == #char "\n" return;

            advance(scanner);
        }

        return;
    }

    paren_depth := 0;
    start := pos;
    while !at_end(scanner) {
        if peek(scanner) == #char "\\" && jaidown_is_punct(peek_next(scanner)) {
            advance(scanner, 2);
            continue;
        }

        if peek(scanner) == #char "(" {
            paren_depth += 1;
            if paren_depth > MAX_LINK_PARENS return;
            advance(scanner);
            continue;
        }

        if peek(scanner) == #char ")" {
            if !paren_depth break;
            paren_depth -= 1;
            advance(scanner);
            continue;
        }

        if is_space(peek(scanner)) {
            if pos == start return;
            break;
        }

        advance(scanner);
    }

    if at_end(scanner) || paren_depth return;

    return slice(source, start, pos - start), true;
}

scan_link_title :: (using scanner: *Inline_Scanner) -> (title := "", ok := false) {
    start_char := peek(scanner);
    end_char: u8;
    if start_char == {
    case #char "\""; #through;
    case #char "'";
        end_char = start_char;
    case #char "(";
        end_char = #char ")";
    case;
        return;
    }

    advance(scanner);
    start := pos;

    while !at_end(scanner) {
        if peek(scanner) == #char "\\" && jaidown_is_punct(peek_next(scanner)) {
            advance(scanner, 2);
            continue;
        }

        if peek(scanner) == end_char {
            title := slice(source, start, pos - start);
            advance(scanner);
            return title, true;
        }

        if end_char == #char ")" && peek(scanner) == #char "(" {
            return;
        }

        advance(scanner);
    }

    return;
}

scan_reference_link :: (parser: *Parser, scanner: *Inline_Scanner, opener_pos: s64, closer_pos: s64) -> (url := "", title := "", ok := false) {
    start := scanner.pos;

    label, label_ok := scan_link_label(scanner);
    if !label_ok {
        scanner.pos = start;
        label = slice(scanner.source, opener_pos, closer_pos - opener_pos);
    } else if !label {
        label = slice(scanner.source, opener_pos, closer_pos - opener_pos);
    }

    normalized_label := normalize_reference_label(parser, label);
    ref, exists := table_find(*parser.references, normalized_label);
    if !exists return;

    return ref.url, ref.title, true;
}

scan_link_label :: (using scanner: *Inline_Scanner) -> (label := "", ok := false) {
    if !match(scanner, #char "[") return;
    start := pos;

    while !at_end(scanner) {
        if is_any(peek(scanner), "[]") break;

        if peek(scanner) == #char "\\" && jaidown_is_punct(peek_next(scanner)) {
            advance(scanner, 2);
        } else {
            advance(scanner);
        }

        if pos - start > MAX_LINK_LABEL_LENGTH return;
    }

    if peek(scanner) == #char "]" {
        label := trim(slice(source, start, pos - start));
        advance(scanner);
        return label, true;
    }

    return;
}

finish_inline_link :: (scanner: *Inline_Scanner, parser: *Parser, opener: *Link_Opener_Node) -> *Node {
    url, title, ok := scan_inline_link(scanner);
    if !ok return null;

    url   = sanitize_url(parser, url);
    title = sanitize_title(parser, title);

    return finish_link(parser, opener, url, title, scanner.col);
}

finish_reference_link :: (scanner: *Inline_Scanner, parser: *Parser, opener: *Link_Opener_Node, closer_pos: s64, end_column: s64) -> *Node {
    url, title, ok := try(scan_reference_link(parser, scanner, opener.pos, closer_pos));
    if !ok return null;

    return finish_link(parser, opener, url, title, end_column);
}

finish_link :: (parser: *Parser, opener: *Link_Opener_Node, url: string, title: string, end_column: s64) -> *Node {
    if !opener.is_image && contains_link(opener.next) return null;

    link: *Base_Link;
    if opener.is_image {
        link = New(Image_Node,, parser.allocator);
    } else {
        link = New(Link_Node,, parser.allocator);
    }

    link.position = opener.position;
    link.end_column = end_column;
    link.url = url;
    link.title = title;

    // Move content from after opener to be children of the new link node
    child := opener.next;
    while child {
        next := child.next;
        append_child(link, child);
        child = next;
    }

    resolve_delimiters(parser, opener.bottom);
    remove_child(opener);

    return link;
}

contains_link :: (node: *Node) -> bool {
    it := node;
    while it {
        if it.kind == NODE_KIND_LINK return true;
        if it.first_child && contains_link(it.first_child) return true;
        it = it.next;
    }
    return false;
}

sanitize_url :: (using parser: *Parser, url: string) -> string {
    result := html_unescape(trim(url),, parser.allocator);
    html_unescape_punct(*result);
    return result;
}

sanitize_title :: (using parser: *Parser, title: string) -> string {
    if !title return "";

    first := title[0];
    last  := title[title.count - 1];

    result: string;
    if (first == #char "'" && last == #char "'") || (first == #char "(" && last == #char ")") || (first == #char "\"" && last == #char "\"") {
        result = slice(title, 1, title.count - 2);
    } else {
        result = title;
    }

    result = html_unescape(result,, parser.allocator);
    html_unescape_punct(*result);

    return result;
}

default_link_parser :: Inline_Parser.{
    trigger = "![]",
    parse = parse_link,
    finalize = finalize_link 
};
