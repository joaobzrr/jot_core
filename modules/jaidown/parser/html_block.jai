open_html_block :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    // TODO: See if we can move this after the scanner save.
    line_info := scan_indent(scanner);

    // NOTE: This is a good case to use as a guide in designing the rollback feature.
    saved := scanner.*;

    start_column := line_info.nonspace_pos + 1;
    advance_to_nonspace(scanner, line_info);

    block_type := scan_html_block_types_1_to_6(scanner);
    scanner.* = saved;

    if block_type {
        node := make_node(HTML_Block_Node, scanner.line_num, start_column,, parser.allocator);
        node.html_type = block_type;

        begin_line(*parser.line_builder, scanner);
        append(*parser.line_builder, slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));
        finish_line(parser, node);

        return node, .NO_CHILDREN;
    }

    if parent.kind == NODE_KIND_PARAGRAPH {
        return null, .NO_CHILDREN;
    }

    last_opened_node := get_last_opened_block(parser).node;
    if last_opened_node.kind == NODE_KIND_PARAGRAPH {
        return null, .NO_CHILDREN;
    }

    if scan_html_block_type_7(scanner) {
        scanner.* = saved;

        node := make_node(HTML_Block_Node, scanner.line_num, start_column,, parser.allocator);
        node.html_type = 7;

        begin_line(*parser.line_builder, scanner);
        append(*parser.line_builder, slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));
        finish_line(parser, node);

        return node, .NO_CHILDREN;
    }

    return null, .NO_CHILDREN;
}

continue_html_block :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) -> Block_Parser_Status {
    html_block := cast(*HTML_Block_Node, node);
    html_type := html_block.html_type;
    assert(html_type >= 1 && html_type <= 7);

    if html_type == {
    case 1; #through;
    case 2; #through;
    case 3; #through;
    case 4; #through;
    case 5;
        if node.lines.count == 1 {
            if scan_html_block_end(node.lines[0], html_type) {
                return .CLOSE;
            }
        }

        content := slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos);

        begin_line(*parser.line_builder, scanner);
        append(*parser.line_builder, content);
        finish_line(parser, node);

        if scan_html_block_end(content, html_type) {
            advance_to_eol(scanner);
            return .CLOSE;
        }

        return .CONTINUE | .NO_CHILDREN;
    case 6; #through;
    case 7;
        line_info := scan_indent(scanner);
        if line_info.blank {
            return .CLOSE;
        }

        begin_line(*parser.line_builder, scanner);
        append(*parser.line_builder, slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));
        finish_line(parser, node);

        return .CONTINUE | .NO_CHILDREN;
    }

    return .CLOSE;
}

close_html_block :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) {
    if node.end_line == node.start_line && !node.end_column {
        node.end_line   = scanner.line_num;
        node.end_column = scanner.source.count;
    }
}

scan_html_block_end :: (line: string, type: int) -> bool {
    assert(type >= 1 && type <= 5);

    if type == 1 {
        candidates := string.["</script>", "</style>", "</pre>", "</textarea>"];
        for candidates if contains(line, it) return true;
    } else if type == 2 {
        return contains(line, "-->");
    } else if type == 3 {
        return contains(line, "?>");
    } else if type == 4 {
        return contains(line, ">");
    } else if type == 5 {
        return contains(line, "]]>");
    }

    return false;
}

html_block_type_6_tag_names :: string.[
    "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center",
    "col", "colgroup", "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset",
    "figcaption", "figure", "footer", "form", "frame", "frameset", "h1", "h2", "h3", "h4", "h5",
    "h6", "head", "header", "hr", "html", "iframe", "legend", "li", "link", "main", "menu", "menuitem",
    "nav", "noframes", "ol", "optgroup", "option", "p", "param", "section", "source", "summary",
    "table", "tbody", "td", "tfoot", "th", "thead", "title", "tr", "track", "ul"
];

scan_html_block_types_1_to_6 :: (scanner: *Block_Scanner) -> u8 {
    if !match(scanner, #char "<") return 0;

    char := peek(scanner);
    if char == #char "!" || char == #char "?" {
        if match(scanner, #char "?")        return 3;
        advance(scanner);
        if match_string(scanner, "--")      return 2;
        if match_string(scanner, "[CDATA[") return 5;
        if match_if(scanner, is_alpha)      return 4;

        return 0;
    }

    is_closing := match(scanner, #char "/");
    if !is_alpha(peek(scanner)) return 0;

    tag_pos := scanner.pos;
    while match_if(scanner, jaidown_is_alphanum) || match(scanner, #char "-") {}

    if !at_eol(scanner) {
        char := peek(scanner);
        if char != #char ">" && !is_space_or_tab(char) {
            return 0;
        }
    }

    tag := slice(scanner.source, tag_pos, scanner.pos - tag_pos);
    if !is_closing && (tag == "script" || tag == "pre" || tag == "style" || tag == "textarea") {
        return 1;
    }

    if array_find(html_block_type_6_tag_names, tag) {
        return 6;
    }

    return 0;
}

scan_html_block_type_7 :: (scanner: *Block_Scanner) -> bool {
    tag, is_closing, tag_ok := scan_html_tag(scanner);
    if !tag_ok return false;

    if !is_closing && (tag == "script" || tag == "pre" || tag == "style" || tag == "textarea") {
        return false;
    }

    while match_if(scanner, is_space_or_tab) {}

    return at_eol(scanner);
}

scan_html_tag :: (using scanner: *$T) -> (tag := "", is_closing := false, ok := false) {
    if !match(scanner, #char "<") return;

    is_closing := match(scanner, #char "/");
    start := pos;

    if !match_if(scanner, is_alpha) return;
    while match_if(scanner, jaidown_is_alphanum) || match(scanner, #char "-") {}

    tag := slice(source, start, pos - start);
    if !tag return;
    if !is_space(peek(scanner)) && !is_any(peek(scanner), "/>") return;

    while !at_eol(scanner) {
        while match_if(scanner, is_space) {}

        if match(scanner, #char ">") || match_string(scanner, "/>") return tag, is_closing, true;
        if is_closing return;

        savepoint := save(scanner);

        if !match_if(scanner, is_alpha) && !match_any(scanner, "_:") { restore(*savepoint); return; }
        while match_if(scanner, jaidown_is_alphanum) || match_any(scanner, ":._-") {}
        while match_if(scanner, is_space) {}

        if !match(scanner, #char "=") continue;

        while match_if(scanner, is_space) {}

        quote := match_any(scanner, "'\"");
        if quote {
            while !at_eol(scanner) && peek(scanner) != quote  advance(scanner);
            if at_eol(scanner) { restore(*savepoint); return; }
            advance(scanner);
        } else {
            html_tag_special_chars :: " \t\r\n\x0b\x0c\"'=<>`";
            if is_any(peek(scanner), html_tag_special_chars) { restore(*savepoint); return; }
            while !is_any(peek(scanner), html_tag_special_chars)  advance(scanner);
        }

        if match(scanner, #char ">") || match_string(scanner, "/>") return tag, is_closing, true;
        if !is_space(peek(scanner)) { restore(*savepoint); return; }
    }

    return;
}

default_html_block_parser :: Block_Parser.{
    trigger = "<",
    open = open_html_block,
    continue_ = continue_html_block,
    close = close_html_block,
    can_interrupt_paragraph = true,
};
