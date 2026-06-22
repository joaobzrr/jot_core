link_reference_paragraph_transformer :: (node: *Node, parser: *Parser) {
    content := resolve_link_reference_definitions(parser, node);
    if is_blank(content) {
        if precedes_blank_line(node) {
            if node.next {
                set_precedes_blank_line(node.next, true);
            } else if node.parent {
                set_precedes_blank_line(node.parent, true);
            }
        }
        remove_child(node);
        return;
    }

    array_reset_keeping_memory(*node.lines);

    lines := split(content, "\n",, parser.allocator);
    array_add(*node.lines, ..lines);
}

resolve_link_reference_definitions :: (parser: *Parser, node: *Node) -> string {
    remaining := join(..node.lines, "\n", after_last = true,, parser.allocator);

    while remaining.count && remaining[0] == #char "[" {
        scanner: Inline_Scanner;
        init(*scanner, remaining, node.start_line, node.start_column);

        label, label_ok := scan_link_label(*scanner);
        if !label_ok || !label return remaining;

        if !match(*scanner, #char ":") return remaining;

        while match_if(*scanner, is_space_or_tab) {}
        while match_if(*scanner, is_line_end_char) {}
        while match_if(*scanner, is_space_or_tab) {}

        url, url_ok := try(scan_link_url(*scanner));
        if !url_ok return remaining;

        before_title := save(*scanner);

        while match_if(*scanner, is_space_or_tab) {}
        while match_if(*scanner, is_line_end_char) {}
        while match_if(*scanner, is_space_or_tab) {}

        if scanner.pos <= before_title.pos return remaining;

        title := try(scan_link_title(*scanner));

        while match_if(*scanner, is_space_or_tab) {}

        if !is_line_end_char(peek(*scanner)) {
            restore(*before_title);

            while match_if(*scanner, is_space_or_tab) {}
            if !is_line_end_char(peek(*scanner)) {
                return remaining;
            }

            while match_if(*scanner, is_line_end_char) {}
        } else {
            while match_if(*scanner, is_line_end_char) {}
        }

        label = normalize_reference_label(parser, label);
        url   = sanitize_url(parser, url);
        title = sanitize_title(parser, title);

        ref := New(Reference,, parser.allocator);
        ref.label = label;
        ref.url   = url;
        ref.title = title;
        table_add(*parser.references, label, ref);

        remaining = slice(remaining, scanner.pos);
    }

    return remaining;
}

normalize_reference_label :: (using parser: *Parser, label: string) -> string {
    result := trim(label);
    result = unicode_case_fold(result,, parser.allocator);
    normalize_whitespace(*result);
    return result;
}

normalize_whitespace :: (text: *string) {
    r, w := 0;
    last_char_was_space := false;

    while r < text.count {
        defer r += 1;

        if is_space(text.data[r]) {
            if last_char_was_space continue;

            text.data[w] = #char " ";
            last_char_was_space = true;
            w += 1;
        } else {
            text.data[w] = text.data[r];
            last_char_was_space = false;
            w += 1;
        }
    }

    text.count = w;
}
