parse_raw_html :: (scanner: *Inline_Scanner, parser: *Parser) -> *Node {
    start_column := scanner.col;

    content, content_ok := try(scan_raw_html(parser, scanner));
    if !content_ok  return null;

    node := make_node(Raw_HTML, scanner.line_num, start_column, end_column = scanner.col,, parser.allocator);

    text := make_node(Text_Node, scanner.line_num, start_column, end_column = scanner.col, first_line = content,, parser.allocator);
    append_child(node, text);

    adjust_newlines(parser, scanner, node, content);

    return node;
}

scan_raw_html :: (using parser: *Parser, using scanner: *Inline_Scanner) -> (html := "", ok := false) {
    // TODO: Rename this now that we renamed scanner to Scanner
    _scanners :: struct {
        scan: #type (scanner: *Inline_Scanner) -> bool;
        flag: Inline_Context_Flags;
    }.[
        .{scan = scan_html_comment,                flag = .SKIP_HTML_COMMENT},
        .{scan = scan_html_cdata,                  flag = .SKIP_HTML_CDATA},
        .{scan = scan_html_declaration,            flag = .SKIP_HTML_DECLARATION},
        .{scan = scan_html_processing_instruction, flag = .SKIP_HTML_PROCESSING_INSTRUCTION},
    ];

    start := pos;
    for _scanner: _scanners {
        if !try(_scanner.scan(scanner)) {
            flags |= _scanner.flag;
            continue;
        }

        return copy_string(slice(source, start, pos - start),, parser.allocator), true;
    }

    _, _, ok := try(scan_html_tag(scanner));
    if ok {
        return copy_string(slice(source, start, pos - start),, parser.allocator), true;
    }

    return;
}

scan_html_comment :: (using scanner: *Inline_Scanner) -> (ok := false) {
    if !match_string(scanner, "<!--") {
        return;
    }

    if match(scanner, #char ">") || match_string(scanner, "->") {
        return true;
    }

    while !at_end(scanner) {
        if match_string(scanner, "-->") {
            return true;
        }
        advance(scanner);
    }

    return;
}

scan_html_cdata :: (using scanner: *Inline_Scanner) -> (ok := false) {
    if !match_string(scanner, "<![CDATA[") return;

    while !at_end(scanner) {
        if match_string(scanner, "]]>") return true;
        advance(scanner);
    }

    return;
}

scan_html_declaration :: (using scanner: *Inline_Scanner) -> (ok := false) {
    if !match_string(scanner, "<!") || !jaidown_is_alpha(peek(scanner)) return;

    while !at_end(scanner) {
        if match(scanner, #char ">") return true;
        advance(scanner);
    }

    return;
}

scan_html_processing_instruction :: (using scanner: *Inline_Scanner) -> (ok := false) {
    if !match_string(scanner, "<?") return;

    while !at_end(scanner) {
        if match_string(scanner, "?>") return true;
        advance(scanner);
    }

    return;
}

default_raw_html_parser :: Inline_Parser.{
    trigger = "<",
    parse = parse_raw_html
};
