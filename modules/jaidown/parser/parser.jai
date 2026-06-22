CODE_BLOCK_INDENT_WIDTH :: 4;

Parser_Config :: struct {
    block_parsers:          []Prioritized(Block_Parser);
    inline_parsers:         []Prioritized(Inline_Parser);
    paragraph_transformers: []Prioritized(Paragraph_Transformer);
}

Parser :: struct {
    allocator: Allocator;
    root: *Node;

    open_blocks:       [..]*Block;
    link_opener_stack: [..]*Link_Opener_Node;
    last_line_length:  s64;

    line_builder:         String_Builder;
    blank_lines_current:  [..]bool;
    blank_lines_previous: [..]bool;

    last_delimiter:          *Delimiter;
    backticks_exhausted:     bool;
    last_backtick_positions: [MAX_BACKTICK_LENGTH+1]s64;
    flags:                   Inline_Context_Flags;

    block_parsers_by_trigger:  [256][..]Block_Parser;
    inline_parsers_by_trigger: [256][..]Inline_Parser;

    paragraph_transformers: [..]Prioritized(Paragraph_Transformer);

    references: Table(string, *Reference);

    store:       []*void;
    store_valid: []bool;
}

Block :: struct {
    node:   *Node;
    parser: Block_Parser;
}

Reference :: struct {
    label: string;
    url:   string;
    title: string;
}

Block_Parser :: struct {
    trigger: string;
    can_interrupt_paragraph:   bool;
    can_open_on_indented_line: bool;

    open:      #type (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status;
    continue_: #type (node:   *Node, scanner: *Block_Scanner, parser: *Parser) -> Block_Parser_Status;
    close:     #type (node:   *Node, scanner: *Block_Scanner, parser: *Parser);
}

Block_Parser_Status :: enum_flags {
    NONE;
    CONTINUE;
    CLOSE;
    HAS_CHILDREN;
    NO_CHILDREN;
    REQUIRES_PARAGRAPH;
}

Paragraph_Transformer :: #type (node: *Node, parser: *Parser);

parse :: (config: *Parser_Config, input: string) -> *Node {
    auto_release_temp();

    parser: Parser;
    remember_allocators(*parser);

    parser.open_blocks.allocator          = temp;
    parser.line_builder.allocator         = temp;
    parser.link_opener_stack.allocator    = temp;
    parser.blank_lines_current.allocator  = temp;
    parser.blank_lines_previous.allocator = temp;

    all_block_parsers: [..]Prioritized(Block_Parser);
    all_block_parsers.allocator = temp;
    array_add(*all_block_parsers, ..default_block_parsers);
    array_add(*all_block_parsers, ..config.block_parsers);
    quick_sort(all_block_parsers, (a, b) => a.priority - b.priority);

    for 0..255 {
        block_parser_array := *parser.block_parsers_by_trigger[it];
        block_parser_array.allocator = temp;
        array_reset_keeping_memory(block_parser_array);
    }

    for all_block_parsers {
        bp := it.value;
        if bp.trigger.count > 0 {
            for bp.trigger array_add(*parser.block_parsers_by_trigger[it], bp);
        } else {
            for 0..255 array_add(*parser.block_parsers_by_trigger[it], bp);
        }
    }

    all_inline_parsers: [..]Prioritized(Inline_Parser);
    all_inline_parsers.allocator = temp;
    array_add(*all_inline_parsers, ..default_inline_parsers);
    array_add(*all_inline_parsers, ..config.inline_parsers);
    quick_sort(all_inline_parsers, (a, b) => a.priority - b.priority);

    for 0..255 {
        inline_parser_array := *parser.inline_parsers_by_trigger[it];
        inline_parser_array.allocator = temp;
        array_reset_keeping_memory(inline_parser_array);
    }

    for all_inline_parsers {
        ip := it.value;

        if ip.trigger.count > 0 {
            for ip.trigger array_add(*parser.inline_parsers_by_trigger[it], ip);
        } else {
            for 0..255 array_add(*parser.inline_parsers_by_trigger[it], ip);
        }
    }

    parser.paragraph_transformers.allocator = temp;
    array_add(*parser.paragraph_transformers, ..default_paragraph_transformers);
    array_add(*parser.paragraph_transformers, ..config.paragraph_transformers);
    quick_sort(parser.paragraph_transformers, (a, b) => a.priority - b.priority);

    parser.store       = NewArray(xx context_key_count + 1, *void,, parser.allocator);
    parser.store_valid = NewArray(xx context_key_count + 1, bool,,  parser.allocator);

    parser.root = New(Document_Node,, parser.allocator);

    scanner: Block_Scanner;
    init(*scanner, input);

    while !at_end(*scanner) {
        process_line(*parser, *scanner);

        parser.last_line_length = scanner.line_end - scanner.line_start;
        advance_line(*scanner);

        Swap(*parser.blank_lines_previous, *parser.blank_lines_current);
        array_reset_keeping_memory(*parser.blank_lines_current);
    }

    close_blocks(*parser, *scanner, parser.open_blocks.count);
    process_inlines(*parser, parser.root);

    return parser.root;
}

process_line :: (using parser: *Parser, scanner: *Block_Scanner) {
    // TODO: Move this somewhere else?
    last_opened_block := get_last_opened_block(parser);
    last_opened_node  := last_opened_block.node;

    // Attempt to match open blocks
    matched_block_count := 0;
    matched_status := Block_Parser_Status.HAS_CHILDREN;
    for block: open_blocks {
        if block.node.kind == NODE_KIND_PARAGRAPH || !block.parser.continue_ {
            break;
        }

        status := block.parser.continue_(block.node, scanner, parser);
        if flag_exists(status, .CLOSE) break;

        matched_status = status;
        matched_block_count += 1;

        // Record blank status at this nesting level after the block's continue_ has
        // consumed its markers. This gives us the correct per-level blank status:
        // a line like ">>" is blank inside the blockquote context even though it's
        // non-blank at the document level.
        line_info := scan_indent(scanner);
        array_add(*blank_lines_current, line_info.blank);
    }

    current_parent: *Node;
    if matched_block_count > 0 {
        current_parent = open_blocks[matched_block_count - 1].node;
    } else {
        current_parent = root;
    }

    current_result := matched_status;

    did_open_block := false;
    while flag_exists(current_result, .HAS_CHILDREN) {
        // Record blank status for this level of the block-opening loop.
        // Together with the entries recorded during continue_ matching above,
        // this gives us a complete per-level blank history for the current line.
        line_info := scan_indent(scanner);
        array_add(*blank_lines_current, line_info.blank);

        if at_eol(scanner) || line_info.blank break;
        savepoint := save(scanner);

        new_block: *Block;
        new_status: Block_Parser_Status;

        trigger := scanner.source[line_info.nonspace_pos];
        block_parsers := block_parsers_by_trigger[trigger];
        for bp: block_parsers {
            if current_parent.kind == NODE_KIND_PARAGRAPH && !bp.can_interrupt_paragraph {
                continue;
            }

            line_info := scan_indent(scanner);
            if line_info.indent >= CODE_BLOCK_INDENT_WIDTH && !bp.can_open_on_indented_line {
                continue;
            }

            savepoint := save(scanner);
            defer restore(*savepoint);

            node, result := bp.open(current_parent, scanner, parser);
            if node {
                new_block = New(Block,, parser.allocator);
                new_block.node   = node;
                new_block.parser = bp;
                new_status       = result;

                commit(*savepoint);
                break;
            }
        }

        if !new_block break;

        if flag_exists(new_status, .REQUIRES_PARAGRAPH) {
            transform_paragraph(parser, last_opened_node);
            if !last_opened_node.parent {
                pop(*open_blocks);
                restore(*savepoint);
                continue;
            }
        }

        if !did_open_block {
            close_blocks(parser, scanner, open_blocks.count - matched_block_count);

            // Set PRECEDES_BLANK_LINE on the first newly opened block only, using the
            // previous line's blank status at this nesting depth.
            if matched_block_count < blank_lines_previous.count {
                set_precedes_blank_line(new_block.node, blank_lines_previous[matched_block_count]);
            }

            did_open_block = true;
        }

        append_child(current_parent, new_block.node);
        array_add(*open_blocks, new_block);

        current_parent = new_block.node;
        current_result = new_status;
    }

    if !did_open_block {
        should_close_blocks := true;
        if last_opened_node.kind == NODE_KIND_PARAGRAPH {
            result := last_opened_block.parser.continue_(last_opened_node, scanner, parser);
            if flag_exists(result, .CONTINUE) {
                should_close_blocks = false;
            }
        }

        if should_close_blocks {
            close_blocks(parser, scanner, open_blocks.count - matched_block_count);
        }
    }
}

close_blocks :: (using parser: *Parser, scanner: *Block_Scanner, to_close: s64) {
    assert(to_close >= 0);
    if to_close == 0 return;

    assert(to_close <= open_blocks.count);

    for 0..to_close-1 {
        block := pop(*open_blocks);
        if block.node.kind == NODE_KIND_PARAGRAPH {
            transform_paragraph(parser, block.node);
        }
        if block.node.parent && block.parser.close {
            block.parser.close(block.node, scanner, parser);
        }
    }
}

transform_paragraph :: (parser: *Parser, node: *Node) {
    for parser.paragraph_transformers {
        it.value(node, parser);
        if !node.parent break;
    }
}

begin_line :: (builder: *String_Builder, scanner: *Block_Scanner) {
    if !scanner.tab_fill return;

    for 0..scanner.tab_fill-1 append(builder, #char " ");

    scanner.tab_fill = 0;
    scanner.pos     += 1;
}

finish_line :: (parser: *Parser, node: *Node) {
    line := builder_to_string(*parser.line_builder,, parser.allocator);
    array_add(*node.lines, line,, parser.allocator);
}

set_precedes_blank_line :: inline (node: *Node, value: bool) {
    if value {
        node.flags |= .PRECEDES_BLANK_LINE;
    } else {
        node.flags &= ~.PRECEDES_BLANK_LINE;
    }
}

precedes_blank_line :: inline (node: *Node) -> bool {
    return flag_exists(node.flags, .PRECEDES_BLANK_LINE);
}

get_last_opened_block :: (parser: *Parser) -> *Block {
    if parser.open_blocks.count > 0 {
        return peek(parser.open_blocks);
    } else {
        dummy_block := New(Block,, parser.allocator);
        dummy_block.node = parser.root;
        return dummy_block;
    }
}

MAX_BACKTICK_LENGTH   :: 1000;
MAX_LINK_LABEL_LENGTH :: 1000;
MAX_LINK_PARENS       :: 32;
MAX_SCHEME_LENGTH     :: 32;

Inline_Context_Flags :: enum_flags u8 {
    SKIP_HTML_COMMENT;
    SKIP_HTML_CDATA;
    SKIP_HTML_DECLARATION;
    SKIP_HTML_PROCESSING_INSTRUCTION;
}

Inline_Parser :: struct {
    trigger: string;

    parse:    #type (scanner: *Inline_Scanner, parser: *Parser) -> *Node;
    finalize: #type (block: *Node, scanner: *Inline_Scanner, parser: *Parser);
}

process_inlines :: (parser: *Parser, root: *Node) {
    visit_node(root, parser, (node: *Node, entering: bool, depth: int, parser: *Parser) -> Visit_Action {
        if entering && (node.kind == NODE_KIND_PARAGRAPH || node.kind == NODE_KIND_HEADING) {
            source := trim_right(join(..node.lines, "\n",, parser.allocator));
            scanner: Inline_Scanner;
            init(*scanner, source, node.start_line, node.content_column);
            parse_inlines(parser, *scanner, node);
        }
        return .CONTINUE;
    });
}

parse_inlines :: (using parser: *Parser, using scanner: *Inline_Scanner, parent: *Node) {
    text_index := 0;
    text_col   := scanner.block_indent;

    while !at_end(scanner) {
        char := peek(scanner);

        if !jaidown_is_punct(char) && !is_line_end_char(char) && !is_any(char, "\\&") {
            advance(scanner);
            continue;
        }

        flush_text(parser, scanner, parent, text_index, text_col);
        text_index = scanner.pos;
        text_col   = scanner.col;

        node: *Node;

        // TODO: Maybe we should consolidate these line ending text nodes with the previous text node?

        // Handle line endings
        if is_line_end_char(char) {
            eol          := scanner.pos;
            start_column := scanner.col;

            match(scanner, #char "\r");
            match(scanner, #char "\n");
            advance_line(scanner);

            node = make_node(Text_Node, scanner.line_num, start_column, end_column = scanner.col,, parser.allocator);
            if eol > 1 && slice(scanner.source, eol - 2, 2) == "  " {
                node.flags |= .LINE_BREAK;
            } else {
                node.flags |= .SOFT_BREAK;
            }
        // Handle backslash escapes
        } else if char == #char "\\" {
            start_column := scanner.col;
            advance(scanner);

            if match_if(scanner, jaidown_is_punct) {
                node = make_node(Text_Node, scanner.line_num, start_column, end_column = scanner.col, first_line = slice(scanner.source, scanner.pos - 1, 1),, parser.allocator);
            } else if is_line_end_char(peek(scanner)) {
                match(scanner, #char "\r");
                match(scanner, #char "\n");

                node = make_node(Text_Node, scanner.line_num, start_column, end_column = scanner.col,, parser.allocator);
                node.flags |= .LINE_BREAK;

                advance_line(scanner);
            } else {
                node = make_node(Text_Node, scanner.line_num, start_column, end_column = scanner.col, first_line = "\\",, parser.allocator);
            }
        // Handle HTML entity references
        } else if char == #char "&" {
            start_column := scanner.col;
            advance(scanner);

            unescaped, adv := html_unescape_entity(scanner.source, scanner.pos);
            if adv {
                advance(scanner, adv);
                node = make_node(Text_Node, scanner.line_num, start_column, end_column = scanner.col, first_line = unescaped,, parser.allocator);
            } else {
                node = make_node(Text_Node, scanner.line_num, start_column, end_column = scanner.col, first_line = "&",, parser.allocator);
            }
        } else {
            parsers := inline_parsers_by_trigger[char];
            for ip: parsers {
                node = ip.parse(scanner, parser);
                if node break;
            }
        }

        if node {
            append_child(parent, node);

            text_index = scanner.pos;
            text_col   = scanner.col;
        } else {
            advance(scanner);
        }
    }

    flush_text(parser, scanner, parent, text_index, text_col);
    text_index = scanner.pos;
    text_col   = scanner.col;

    resolve_delimiters(parser, null);

    for default_inline_parsers {
        ip := it.value;
        if ip.finalize ip.finalize(parent, scanner, parser);
    }
}

make_node :: ($T: Type, start_line: s64, start_column: s64, end_line: s64 = -1, end_column: s64 = -1, content_column: s64 = -1, first_line := "", allocator := context.allocator) -> *T {
    node := New(T,, allocator);
    node.lines.allocator = allocator;

    node.start_line     = start_line;
    node.start_column   = start_column;

    node.end_line       = ifx end_line       != -1 then end_line       else start_line;
    node.end_column     = ifx end_column     != -1 then end_column     else start_column;
    node.content_column = ifx content_column != -1 then content_column else start_column;

    if first_line array_add(*node.lines, first_line);

    return node;
}

flush_text :: (parser: *Parser, scanner: *Inline_Scanner, parent: *Node, text_index: s64, text_column: s64) {
    content := slice(scanner.source, text_index, scanner.pos - text_index);
    if is_line_end_char(peek(scanner)) {
        content = trim_right(content);
    }

    text := make_node(Text_Node, scanner.line_num, text_column, end_column = scanner.col, first_line = content,, parser.allocator);
    append_child(parent, text);
}

adjust_newlines :: (parser: *Parser, scanner: *Inline_Scanner, node: *Node, content: string) {
    newline_count := 0;
    chars_on_last_line := 0;

    for content {
        if it == #char "\n" {
            newline_count += 1;
            chars_on_last_line = 0;
        } else {
            chars_on_last_line += 1;
        }
    }

    if !newline_count return;

    node.end_line  += newline_count;
    node.end_column = chars_on_last_line + scanner.block_indent + 1;

    scanner.line_num  += newline_count;
    scanner.line_start = scanner.pos - chars_on_last_line;
}

default_block_parsers :: Prioritized(Block_Parser).[
    .{ value = default_setext_heading_parser,      priority =  100 },
    .{ value = default_thematic_break_parser,      priority =  200 },
    .{ value = default_list_parser,                priority =  300 },
    .{ value = default_list_item_parser,           priority =  400 },
    .{ value = default_indented_code_block_parser, priority =  500 },
    .{ value = default_atx_heading_parser,         priority =  600 },
    .{ value = default_fenced_code_block_parser,   priority =  700 },
    .{ value = default_blockquote_parser,          priority =  800 },
    .{ value = default_html_block_parser,          priority =  900 },
    .{ value = default_paragraph_parser,           priority = 1000 }
];

default_inline_parsers :: Prioritized(Inline_Parser).[
    .{ value = default_code_span_parser, priority = 100 },
    .{ value = default_link_parser,      priority = 200 },
    .{ value = default_autolink_parser,  priority = 300 },
    .{ value = default_raw_html_parser,  priority = 400 },
    .{ value = default_emphasis_parser,  priority = 500 }
];

default_paragraph_transformers :: Prioritized(Paragraph_Transformer).[
    .{ value = link_reference_paragraph_transformer, priority = 0 }
];
