parse_document :: (doc: *Document, text: string) {
    parser_config: Jaidown.Parser_Config;

    inline_parsers: [..]Jaidown.Prioritized(Jaidown.Inline_Parser);
    inline_parsers.allocator = temp;
    array_add(*inline_parsers, .{ value = block_id_parser,         priority  = 50 });
    array_add(*inline_parsers, .{ value = Jaidown.wikilink_parser, priority = 100 });
    array_add(*inline_parsers, .{ value = block_reference_parser,  priority = 150 });
    parser_config.inline_parsers = inline_parsers;

    doc.doc_node = Jaidown.parse(*parser_config, text);

    Visitor_Data :: struct {
        file_id:      File_ID;
        blocks:       [..]Block;
        refs:         [..]Reference;
        diagnostics:  [..]Diagnostic;
        has_root:     bool;

        Block_Stack_Entry :: struct {
            index: s64;
            flags: Block_Stack_Entry_State;
        }

        Block_Stack_Entry_State :: enum_flags {
            NONE;
            HAS_NESTED_LIST;
            HAS_CHILDREN;
            HAS_ID;
        }

        block_stack: [..]Block_Stack_Entry;
    }

    add_diagnostic :: (data: *Visitor_Data, node: *Jaidown.Node, code: string, message: string) {
        diagnostic: Diagnostic;
        diagnostic.range = get_node_range(node);
        diagnostic.severity = .WARNING;
        diagnostic.code = code;
        diagnostic.message = message;
        array_add(*data.diagnostics, diagnostic);
    }

    data: Visitor_Data;
    data.file_id = doc.file_id;

    Jaidown.visit_node(doc.doc_node, *data, (node: *Jaidown.Node, entering: bool, depth: int, data: *Visitor_Data) -> Jaidown.Visit_Action {
        if node.kind == {
        case Jaidown.NODE_KIND_DOCUMENT;
            // Ignore
        case Jaidown.NODE_KIND_LIST;
            if !entering return .CONTINUE;

            if depth == 1 {
                if data.has_root {
                    add_diagnostic(data, node, "invalid-outline", "Document can only have one root list.");
                    return .SKIP_CHILDREN;
                }
                data.has_root = true;
            } else {
                entry := *data.block_stack[data.block_stack.count-1];
                if entry.flags & .HAS_CHILDREN {
                    add_diagnostic(data, node, "invalid-outline", "List item can have at most one nested list.");
                    return .SKIP_CHILDREN;
                }
                entry.flags |= .HAS_CHILDREN | .HAS_NESTED_LIST;
            }
        case Jaidown.NODE_KIND_LIST_ITEM;
            if entering {
                block: Block;
                block.file_id = data.file_id;
                block.range = get_node_range(node);
                block.content_start_line = block.range.start.row;
                block.content_end_line   = block.range.end.row;

                if data.block_stack.count > 0 {
                    parent_entry := *data.block_stack[data.block_stack.count - 1];
                    parent := data.blocks[parent_entry.index];
                    block.parent_id = parent.id;
                }

                array_add(*data.blocks, block);

                entry: Visitor_Data.Block_Stack_Entry;
                entry.index = data.blocks.count - 1;
                array_add(*data.block_stack, entry);
            } else {
                entry := pop(*data.block_stack);
                if entry.flags & .HAS_ID == 0 {
                    block := *data.blocks[entry.index];
                    block.id = generate_transient_block_id(block.file_id, block.content_start_line);
                }
            }
        case NODE_KIND_BLOCK_ID;
            if !entering return .CONTINUE;

            block_id_node := cast(*Block_ID_Node, node);
            if is_block_id_valid(block_id_node.value) {
                entry := *data.block_stack[data.block_stack.count - 1];
                if entry.flags & .HAS_ID == 0 {
                    block := *data.blocks[entry.index];
                    block.id = copy_string(block_id_node.value);
                    block.id_range = get_node_range(block_id_node);
                    block.has_persistent_id = true;
                    entry.flags |= .HAS_ID;
                } else {
                    add_diagnostic(data, node, "redundant-block-id", "Redundant block ID. Only the first valid ID is used.");
                }
            } else {
                add_diagnostic(data, node, "invalid-block-id", "Invalid block ID. Must be 7 characters using only 0-9 and a-z (excluding i, l, o, u).");
            }
        case Jaidown.NODE_KIND_LINK;
            if !entering return .CONTINUE;

            ref: Reference;
            ref.kind = .FILE;
            ref.file_id = data.file_id;
            ref.range = get_node_range(node);
            ref.target = copy_string(cast(*Jaidown.Link_Node, node).url);
            array_add(*data.refs, ref);
        case Jaidown.NODE_KIND_WIKILINK;
            if !entering return .CONTINUE;

            ref: Reference;
            ref.kind = .FILE;
            ref.file_id = data.file_id;
            ref.range = get_node_range(node);
            ref.target = copy_string(cast(*Jaidown.Wikilink_Node, node).target);
            array_add(*data.refs, ref);
        case NODE_KIND_BLOCK_REFERENCE;
            if !entering return .CONTINUE;

            ref: Reference;
            ref.kind = .BLOCK;
            ref.file_id = data.file_id;
            ref.range = get_node_range(node);
            ref.target = copy_string(cast(*Block_Reference_Node, node).block_id);
            array_add(*data.refs, ref);
        case;
            if !entering return .CONTINUE;

            if depth == 1 {
                add_diagnostic(data, node, "invalid-outline", "Document root must be a list.");
                return .SKIP_CHILDREN;
            }

            entry := *data.block_stack[data.block_stack.count - 1];
            if entry.flags & .HAS_CHILDREN {
                add_diagnostic(data, node, "invalid-outline", "Content must come before nested list.");
                return .SKIP_CHILDREN;
            }
        }

        return .CONTINUE;
    });

    doc.blocks = data.blocks;
    doc.refs = data.refs;
    doc.diagnostics = data.diagnostics;
}

get_node_range :: (node: *Jaidown.Node) -> Range {
    return .{
        start = .{row = xx (node.start_line - 1), col = xx (node.start_column - 1)},
        end   = .{row = xx (node.end_line - 1),   col = xx (node.end_column - 1)}
    };
}
