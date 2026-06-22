parse_autolink :: (scanner: *Inline_Scanner, parser: *Parser) -> *Node {
    start_column := scanner.col;

    uri, uri_ok := try(scan_autolink_uri(scanner));
    if uri_ok return make_autolink(parser, scanner.line_num, start_column, scanner.col, uri, false);

    email, email_ok := try(scan_autolink_email(scanner));
    if email_ok return make_autolink(parser, scanner.line_num, start_column, scanner.col, email, true);

    return null;
}

scan_autolink_uri :: (using scanner: *Inline_Scanner) -> (uri := "", ok := false) {
    if !match(scanner, #char "<") return;
    start := pos;

    if !match_if(scanner, is_alpha) return;

    scheme_length := 1;
    while !at_end(scanner) {
        if match_if(scanner, jaidown_is_alphanum) || match_any(scanner, ".+-") {
            scheme_length += 1;
            if scheme_length > 32 return;
        } else {
            break;
        }
    }

    if scheme_length < 2 || scheme_length > MAX_SCHEME_LENGTH return;

    if !match(scanner, #char ":") return;

    while !at_end(scanner) {
        if peek(scanner) == #char ">" {
            uri := slice(source, start, pos - start);
            advance(scanner);
            return uri, true;
        }

        if match_if(scanner, jaidown_is_control_char) || match_any(scanner, " <") {
            return;
        }

        advance(scanner);
    }

    return;
}


scan_autolink_email :: (using scanner: *Inline_Scanner) -> (email := "", ok := false) {
    if !match(scanner, #char "<") return;
    start := pos;

    email_username_special_chars :: ".!#$%&'*+/=?^_`{|}~-";

    if !match_if(scanner, jaidown_is_alphanum) && !match_any(scanner, email_username_special_chars) return;
    while match_if(scanner, jaidown_is_alphanum) || match_any(scanner, email_username_special_chars) {}

    if !match(scanner, #char "@") return;

    last_label_ended_with_dot := false;

    while !at_end(scanner) {
        if !jaidown_is_alphanum(peek(scanner)) break;
        advance(scanner);

        label_length := 1;
        last_was_hyphen := false;

        while !at_end(scanner) && label_length < 62 {
            char := peek(scanner);
            if jaidown_is_alphanum(char) {
                advance(scanner);
                label_length += 1;
                last_was_hyphen = false;
            } else if char == #char "-" {
                advance(scanner);
                label_length += 1;
                last_was_hyphen = true;
            } else {
                break;
            }
        }

        if last_was_hyphen return;

        last_label_ended_with_dot = match(scanner, #char ".");
        if !last_label_ended_with_dot break;
    }

    if last_label_ended_with_dot return;
    if !match(scanner, #char ">") return;

    email := slice(source, start, pos - start - 1);
    return email, true;
}

make_autolink :: (parser: *Parser, line: s64, start_column: s64, end_column: s64, url: string, is_email: bool) -> *Node {
    link := make_node(Link_Node, line, start_column, end_column = end_column,, parser.allocator);

    cleaned_url := trim(url);
    if is_email {
        cleaned_url = html_unescape(cleaned_url,, temp);
        link.url = sprint("mailto:%", cleaned_url,, parser.allocator);
    } else {
        link.url = html_unescape(cleaned_url,, parser.allocator);
    }

    text := New(Text_Node,, parser.allocator);
    text.position = link.position;
    append_child(link, text);

    array_add(*text.lines, html_unescape(url,, parser.allocator));

    return link;
}

default_autolink_parser :: Inline_Parser.{
    trigger = "<",
    parse = parse_autolink
};
