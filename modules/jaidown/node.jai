Node_Kind :: #type,distinct u32;

node_type_count := cast(Node_Kind, 0);

register_node_type :: () -> Node_Kind #compile_time {
    node_type_count += 1;
    return node_type_count;
}

NODE_KIND_DOCUMENT       :: #run register_node_type();
NODE_KIND_BLOCKQUOTE     :: #run register_node_type();
NODE_KIND_LIST           :: #run register_node_type();
NODE_KIND_LIST_ITEM      :: #run register_node_type();
NODE_KIND_CODE_BLOCK     :: #run register_node_type();
NODE_KIND_HTML_BLOCK     :: #run register_node_type();
NODE_KIND_PARAGRAPH      :: #run register_node_type();
NODE_KIND_HEADING        :: #run register_node_type();
NODE_KIND_THEMATIC_BREAK :: #run register_node_type();
NODE_KIND_TEXT           :: #run register_node_type();
NODE_KIND_CODE_SPAN      :: #run register_node_type();
NODE_KIND_RAW_HTML       :: #run register_node_type();
NODE_KIND_EMPHASIS       :: #run register_node_type();
NODE_KIND_LINK           :: #run register_node_type();
NODE_KIND_IMAGE          :: #run register_node_type();

Node :: struct {
    using position: Position;

    parent:      *Node;
    first_child: *Node;
    last_child:  *Node;
    prev:        *Node;
    next:        *Node;

    // Lines accumulated during block parsing for inspecting previous content.
    // Populated by add_line() and cleared by the parser when the block is closed.
    lines: [..]string;

    type:  Node_Type;
    kind:  Node_Kind;
    flags: Node_Flags;
}

Node_Type :: enum {
    INVALID;
    BLOCK;
    INLINE;
}

Position :: struct {
    start_line:     s64;
    start_column:   s64;
    content_column: s64;
    end_line:       s64;
    end_column:     s64;
}

Node_Flags :: enum_flags u8 {
    PRECEDES_BLANK_LINE  :: 0x2;
    LIST_LAST_LINE_BLANK :: 0x8;
    SOFT_BREAK           :: 0x10;
    LINE_BREAK           :: 0x20;
}

Blockquote_Node :: struct {
    #as using base: Node;
    type = .BLOCK;
    kind = NODE_KIND_BLOCKQUOTE;
}

Code_Block_Node :: struct {
    #as using base: Node;
    type = .BLOCK;
    kind = NODE_KIND_CODE_BLOCK;

    fence_char:   u8;
    fence_length: s64;
    fence_offset: s64;
    info:         string;
}

Code_Span_Node :: struct {
    #as using base: Node;
    type = .INLINE;
    kind = NODE_KIND_CODE_SPAN;
}

Document_Node :: struct {
    #as using base: Node;
    type = .BLOCK;
    kind = NODE_KIND_DOCUMENT;
}

Emphasis_Node :: struct {
    #as using base: Node;
    type = .INLINE;
    kind = NODE_KIND_EMPHASIS;

    is_strong: bool;
}

HTML_Block_Node :: struct {
    #as using base: Node;
    type = .BLOCK;
    kind = NODE_KIND_HTML_BLOCK;

    html_type: u8;
}

Heading_Node :: struct {
    #as using base: Node;
    type = .BLOCK;
    kind = NODE_KIND_HEADING;

    level: u8;
}

Image_Node :: struct {
    #as using link: Base_Link;
    kind = NODE_KIND_IMAGE;
}

Link_Node :: struct {
    #as using link: Base_Link;
    kind = NODE_KIND_LINK;
}

Base_Link :: struct {
    #as using base: Node;
    type = .INLINE;

    url:   string;
    title: string;
}

List_Node :: struct {
    #as using base: Node;
    type = .BLOCK;
    kind = NODE_KIND_LIST;

    using data: List_Data;
}

List_Item_Node :: struct {
    #as using base: Node;
    type = .BLOCK;
    kind = NODE_KIND_LIST_ITEM;

    using data: List_Data;
}

List_Data :: struct {
    marker_offset: s64;
    marker_length: s64;
    padding:       s64;
    start:         s64;
    ordered:       bool;
    tight:         bool;
    marker_char:   u8;
}

Paragraph_Node :: struct {
    #as using base: Node;
    type = .BLOCK;
    kind = NODE_KIND_PARAGRAPH;
}

Raw_HTML :: struct {
    #as using base: Node;
    type = .INLINE;
    kind = NODE_KIND_RAW_HTML;
}

Text_Node :: struct {
    #as using base: Node;
    type = .INLINE;
    kind = NODE_KIND_TEXT;
}

Thematic_Break :: struct {
    #as using base: Node;
    type = .BLOCK;
    kind = NODE_KIND_THEMATIC_BREAK;
}

Visit_Action :: enum {
    CONTINUE;
    SKIP_CHILDREN;
    STOP;
}

visit_node :: (root: *Node, user_data: $T, callback: (node: *Node, entering: bool, depth: int, user_data: T) -> Visit_Action) {
    if !root return;

    depth := 0;
    next_node     := root;
    next_entering := true;

    while next_node {
        node     := next_node;
        entering := next_entering;

        action := callback(node, entering, depth, user_data);

        if action == .STOP break;

        if entering {
            if action == .SKIP_CHILDREN {
                next_entering = false;
            } else if node.first_child {
                next_node = node.first_child;
                next_entering = true;
                depth += 1;
            } else {
                next_entering = false;
            }
        } else if node == root {
            break;
        } else if node.next {
            next_node = node.next;
            next_entering = true;
        } else if node.parent {
            next_node = node.parent;
            next_entering = false;
            depth -= 1;
        } else {
            assert(false);
        }
    }
}

append_child :: (parent: *Node, child: *Node) {
    if child.parent remove_child(child);

    if !parent.first_child {
        parent.first_child = child;
        child.next = null;
        child.prev = null;
    } else {
        parent.last_child.next = child;
        child.prev = parent.last_child;
    }

    child.parent = parent;
    parent.last_child = child;
}

remove_child :: (node: *Node) {
    if !node return;

    if node.prev  node.prev.next = node.next;
    if node.next  node.next.prev = node.prev;

    parent := node.parent;
    if parent {
        if parent.first_child == node  parent.first_child = node.next;
        if parent.last_child  == node  parent.last_child  = node.prev;
    }

    node.parent = null;
    node.next = null;
    node.prev = null;
}

insert_before :: (anchor: *Node, node: *Node) -> bool {
    if !anchor || !node return false;

    if !anchor.parent {
        return false;
    }

    remove_child(node);

    old_prev := anchor.prev;
    if old_prev {
        old_prev.next = node;
    }

    node.prev = old_prev;
    node.next = anchor;
    anchor.prev = node;

    parent := anchor.parent;
    node.parent = parent;

    if parent && !old_prev {
        parent.first_child = node;
    }

    return true;
}

insert_after :: (anchor: *Node, node: *Node) -> bool {
    if !anchor || !anchor.parent || !node return false;

    if anchor.next return insert_before(anchor.next, node);

    append_child(anchor.parent, node);
    return true;
}

replace_child :: (old: *Node, new: *Node) {
    insert_before(old, new);
    remove_child(old);
}

print_ast :: (builder: *String_Builder, root: *Node) {
    visit_node(root, builder, (node: *Node, entering: bool, depth: int, builder: *String_Builder) -> Visit_Action {
        if !entering return .CONTINUE;

        append(builder, repeat(#char " ", depth * 2));
        append(builder, get_node_name(node.kind));

        if node.kind == {
        case NODE_KIND_LIST_ITEM;
            item := cast(*List_Node, node);
            print_to_builder(builder, "(marker_offset=%)", item.marker_offset);
        }

        append(builder, "\n");

        return .CONTINUE;
    });
}

// TODO: Get rid of this eventually when make it so that nodes register their own names.
get_node_name :: (node_kind: Node_Kind) -> string {
    if node_kind == {
    case NODE_KIND_DOCUMENT;
        return "Document";
    case NODE_KIND_BLOCKQUOTE;
        return "Blockquote";
    case NODE_KIND_LIST;
        return "List";
    case NODE_KIND_LIST_ITEM;
        return "ListItem";
    case NODE_KIND_CODE_BLOCK;
        return "CodeBlock";
    case NODE_KIND_HTML_BLOCK;
        return "HTMLBlock";
    case NODE_KIND_PARAGRAPH;
        return "Paragraph";
    case NODE_KIND_HEADING;
        return "Heading";
    case NODE_KIND_THEMATIC_BREAK;
        return "ThematicBreak";
    case NODE_KIND_TEXT;
        return "Text";
    case NODE_KIND_CODE_SPAN;
        return "CodeSpan";
    case NODE_KIND_RAW_HTML;
        return "RawHTML";
    case NODE_KIND_EMPHASIS;
        return "Emphasis";
    case NODE_KIND_LINK;
        return "Link";
    case NODE_KIND_IMAGE;
        return "Image";
    case;
        return "";
    }
}
