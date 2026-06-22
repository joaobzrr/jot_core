Renderer :: struct {
    builder:        *String_Builder;
    node_renderers: []Node_Renderer;
    sourcepos:      bool;

    renderer_table: Table(Node_Kind, Render_Proc);
}

Render_Proc :: #type (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action;

Node_Renderer :: struct {
    kind:   Node_Kind;
    render: Render_Proc;
}

// TODO: Get rid of this one
render :: (renderer: *Renderer, builder: *String_Builder, root: *Node) {
    renderer.builder = builder;

    table_set(*renderer.renderer_table, NODE_KIND_BLOCKQUOTE,     render_blockquote);
    table_set(*renderer.renderer_table, NODE_KIND_LIST,           render_list);
    table_set(*renderer.renderer_table, NODE_KIND_LIST_ITEM,      render_list_item);
    table_set(*renderer.renderer_table, NODE_KIND_CODE_BLOCK,     render_code_block);
    table_set(*renderer.renderer_table, NODE_KIND_HTML_BLOCK,     render_html_block);
    table_set(*renderer.renderer_table, NODE_KIND_PARAGRAPH,      render_paragraph);
    table_set(*renderer.renderer_table, NODE_KIND_HEADING,        render_heading);
    table_set(*renderer.renderer_table, NODE_KIND_THEMATIC_BREAK, render_thematic_break);
    table_set(*renderer.renderer_table, NODE_KIND_TEXT,           render_text);
    table_set(*renderer.renderer_table, NODE_KIND_CODE_SPAN,      render_code_span);
    table_set(*renderer.renderer_table, NODE_KIND_RAW_HTML,       render_raw_html);
    table_set(*renderer.renderer_table, NODE_KIND_EMPHASIS,       render_emphasis);
    table_set(*renderer.renderer_table, NODE_KIND_LINK,           render_link);
    table_set(*renderer.renderer_table, NODE_KIND_IMAGE,          render_image);

    for r: renderer.node_renderers {
        table_set(*renderer.renderer_table, r.kind, r.render);
    }

    visit_node(root, renderer, (node: *Node, entering: bool, depth: int, renderer: *Renderer) -> Visit_Action {
        render_proc, exists := table_find(*renderer.renderer_table, node.kind);
        if !exists return .CONTINUE;

        return render_proc(renderer, node, entering);
    });
}

render_blockquote :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    ensure_newline(renderer);

    if entering {
        append(builder, "<blockquote");
        if sourcepos render_sourcepos(renderer, node);
        append(builder, ">");
    } else {
        append(builder, "</blockquote>\n");
    }

    return .CONTINUE;
}

render_list :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    ensure_newline(renderer);

    list := cast(*List_Node, node);
    tag := ifx list.ordered then "ol" else "ul";

    if entering {
        print_to_builder(builder, "<%", tag);
        if list.ordered && list.start != 1 {
            print_to_builder(builder, " start=\"%\"", list.start);
        }

        if sourcepos render_sourcepos(renderer, node);

        append(builder, ">");
    } else {
        print_to_builder(builder, "</%>\n", tag);
    }

    return .CONTINUE;
}

render_list_item :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if entering {
        ensure_newline(renderer);
        append(builder, "<li");
        if sourcepos render_sourcepos(renderer, node);
        append(builder, ">");
    } else {
        append(builder, "</li>\n");
    }

    return .CONTINUE;
}

render_thematic_break :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if !entering return .CONTINUE;

    ensure_newline(renderer);
    append(builder, "<hr");
    if sourcepos render_sourcepos(renderer, node);
    append(builder, " />\n");

    return .CONTINUE;
}

render_heading :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    heading := cast(*Heading_Node, node);

    if entering {
        ensure_newline(renderer);
        print_to_builder(builder, "<h%1", heading.level);
        if sourcepos render_sourcepos(renderer, node);
        append(builder, ">");
    } else {
        print_to_builder(builder, "</h%>\n", heading.level);
    }

    return .CONTINUE;
}

render_code_block :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if !entering return .CONTINUE;

    code_block := cast(*Code_Block_Node, node);

    ensure_newline(renderer);
    append(builder, "<pre><code"); 

    if code_block.fence_char != 0 && code_block.info {
        print_to_builder(builder, " class=\"language-%\"", code_block.info);
    }

    if sourcepos render_sourcepos(renderer, node);

    append(builder, ">");
    for line: node.lines {
        append(builder, html_escape(line));
        append(builder, "\n");
    }
    append(builder, "</code></pre>\n");

    return .CONTINUE;
}

render_html_block :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if !entering return .CONTINUE;

    ensure_newline(renderer);
    for line: node.lines {
        append(builder, line);
        append(builder, "\n");
    }

    return .CONTINUE;
}

render_paragraph :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    tight := node.parent.kind == NODE_KIND_LIST_ITEM && cast(*List_Node, node.parent.parent).tight;
    if tight return .CONTINUE;

    if entering {
        ensure_newline(renderer);
        append(builder, "<p");
        if sourcepos render_sourcepos(renderer, node);
        append(builder, ">");

    } else {
        append(builder, "</p>\n");
    }

    return .CONTINUE;
}

render_text :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if !entering return .CONTINUE;

    if flag_exists(node.flags, .LINE_BREAK) {
        append(builder, "<br />\n");
    } else if flag_exists(node.flags, .SOFT_BREAK) {
        append(builder, "\n");
    // TODO: We are forced to put this length check here because we're
    // getting text nodes with empty content. We should stop that from
    // happening and remove this check once we do so.
    } else if node.lines.count > 0 {
        append(builder, html_escape(node.lines[0]));
    }

    return .CONTINUE;
}

render_code_span :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if !entering return .CONTINUE;

    content := "";
    if node.first_child && node.first_child.kind == NODE_KIND_TEXT {
        content = node.first_child.lines[0];
    }

    print_to_builder(builder, "<code>%</code>", html_escape(content));
    return .SKIP_CHILDREN;
}

render_raw_html :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if !entering return .CONTINUE;

    content := "";
    if node.first_child && node.first_child.kind == NODE_KIND_TEXT {
        content = node.first_child.lines[0];
    }

    append(builder, content);
    return .SKIP_CHILDREN;
}

render_emphasis :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    emphasis := cast(*Emphasis_Node, node);
    tag := ifx emphasis.is_strong then "strong" else "em";

    if entering {
        print_to_builder(builder, "<%", tag);
        if sourcepos render_sourcepos(renderer, node);
        append(builder, ">");
    } else {
        print_to_builder(builder, "</%>", tag);
    }

    return .CONTINUE;
}

render_link :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if entering {
        link := cast(*Link_Node, node);

        print_to_builder(builder, "<a href=\"%\"", html_escape_href(link.url));
        if link.title print_to_builder(builder, " title=\"%\"", html_escape(link.title));
        if sourcepos render_sourcepos(renderer, node);
        append(builder, ">");
    } else {
        append(builder, "</a>");
    }

    return .CONTINUE;
}

render_image :: (using renderer: *Renderer, node: *Node, entering: bool) -> Visit_Action {
    if !entering return .CONTINUE;

    link := cast(*Link_Node, node);
    print_to_builder(builder, "<img src=\"%\"", link.url);

    append(builder, " alt=\"");
    render_plain(renderer, node);
    append(builder, "\"");

    if link.title {
        print_to_builder(builder, " title=\"%\"", html_escape(link.title));
    }

    append(builder, " />");
    return .SKIP_CHILDREN;
}

render_plain :: (using renderer: *Renderer, node: *Node) {
    child := node.first_child;
    while child {
        // TODO: We are forced to put this length check here because we're
        // getting text nodes with empty content. We should stop that from
        // happening and remove this check once we do so.
        if child.kind == NODE_KIND_TEXT && child.lines.count > 0 {
            append(builder, html_escape(child.lines[0]));
        } else {
            render_plain(renderer, child);
        }
        child = child.next;
    }
}

render_sourcepos :: (using renderer: *Renderer, node: *Node) {
    print_to_builder(builder, " data-start-line=\"%\"", node.start_line);
    print_to_builder(builder, " data-start-col=\"%\"",  node.start_column);
    print_to_builder(builder, " data-end-line=\"%\"",   node.end_line);
    print_to_builder(builder, " data-end-col=\"%\"",    node.end_column);
}

ensure_newline :: (using renderer: *Renderer) {
    // TODO: Is this actually the right way to do this? lol
    buffer := get_current_buffer(builder);
    if !buffer.count return;
    buffer_data := get_buffer_data(buffer);
    last_char := (buffer_data + (buffer.count - 1)).*;
    if last_char != #char "\n" append(builder, "\n");
}
