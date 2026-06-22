NODE_KIND_WIKILINK :: #run register_node_type();

Wikilink_Node :: struct {
    #as using base: Node;
    type = .INLINE;
    kind = NODE_KIND_WIKILINK;

    target:   string;
    fragment: string;
    embed:    bool;
}

parse_wikilink :: (scanner: *Inline_Scanner, parser: *Parser) -> *Node {
    savepoint := save(scanner);

    start_pos := scanner.pos;
    start_col := scanner.col;

    embed := match(scanner, #char "!");
    if !match_string(scanner, "[[") {
        restore(*savepoint);
        return null;
    }

    pipe_pos, closer_pos := -1;
    while !at_end(scanner) {
        if match_string(scanner, "]]") {
            closer_pos = scanner.pos - 2;
            break;
        }

        if pipe_pos == -1 && peek(scanner) == #char "|" {
            pipe_pos = scanner.pos;
        }

        advance(scanner);
    }

    if closer_pos == -1 {
        restore(*savepoint);
        return null;
    }

    after_opener_pos := start_pos + ifx embed then 3 else 2;
    address_end := ifx pipe_pos >= 0 then pipe_pos else closer_pos;
    address := trim(slice(scanner.source, after_opener_pos, address_end - after_opener_pos));

    node := make_node(Wikilink_Node, scanner.line_num, start_col, end_column = scanner.col,, parser.allocator);
    node.embed = embed;

    hash_offset := find_index_from_left(address, #char "#");
    if hash_offset != -1 {
        node.target   = slice(address, 0, hash_offset);
        node.fragment = slice(address, hash_offset + 1, address.count - hash_offset - 1);
    } else {
        node.target = address;
    }

    label: string;
    if pipe_pos >= 0 {
        label_start := pipe_pos + 1;
        label = trim(slice(scanner.source, label_start, closer_pos - label_start));
    } else {
        label = node.target;
    }

    text := New(Text_Node,, parser.allocator);
    text.position = node.position;
    append_child(node, text);
    array_add(*text.lines, label);

    return node;
}

wikilink_parser :: Inline_Parser.{
    trigger = "![",
    parse = parse_wikilink
};

render_wikilink :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if entering {
        wikilink := cast(*Wikilink_Node, node);

        print_to_builder(builder, "<a href=\"%\"", html_escape_href(wikilink.target));
        if sourcepos render_sourcepos(renderer, node);
        append(builder, ">");
    } else {
        append(builder, "</a>");
    }

    return .CONTINUE;
}
