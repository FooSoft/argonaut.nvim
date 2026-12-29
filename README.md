# Argonaut

Argonaut is a Neovim extension for manipulating function arguments, lists, and dictionaries. It is the successor to ArgWrap, a much more basic extension I created for Vim many years ago. Argonaut has more features, handles edge cases better, and is much easier to work on compared to its predecessor.

![Argonaut demo: toggling a call and the table nested in it, fitting a long table before and after deleting two of its arguments, and swapping parameters and arguments](img/argonaut.gif)

Features include:

*   Wrapping and unwrapping of argument lists.
*   Reformatting argument lists for consistency.
*   Wrapping argument lists only when they do not fit on one line.
*   Navigating forwards and backwards in argument lists.
*   Declaring text objects for individual arguments.
*   Swapping arguments with their neighbors.

## Configuration

The plugin is configured via the `setup` function. Options may be provided to change the default settings shown below.

```lua
require('argonaut').setup({
    brace_last_indent = false,
    brace_last_wrap = true,
    brace_pad = false,
    comma_last = false,
    comma_prefix = false,
    comma_prefix_indent = false,
    fit_cols = 0,
    limit_cols = 512,
    limit_rows = 64,
    notify = false,
    by_filetype = {
        go = {comma_last = true},
    },
})
```

Global options can be overridden for specific file types by inserting a configuration in the `by_filetype` table. In the sample configuration shown above, we force all wrapped brace ranges in Go to end with a comma.

Per-brace configuration is possible by assigning tables instead of raw values. The following configuration only pads curly braces:

```lua
brace_pad = {['{'] = true},
```

The table should be keyed on the type of opening brace you wish to specialize, where `*` matches everything.
Braces without an entry use the default value. All options except `notify` can be specialized this way.

Unknown options and values of the wrong type are reported with a warning and ignored.

Full documentation is available with `:help argonaut`.

#### `brace_last_indent`

Specifies if the closing brace should be indented to argument depth.

```lua
-- brace_last_indent = true

Foo(
    wibble,
    wobble,
    wubble
    )
```

```lua
-- brace_last_indent = false

Foo(
    wibble,
    wobble,
    wubble
)
```

#### `brace_last_wrap`

Specifies if the closing brace should be wrapped to a new line.

```lua
-- brace_last_wrap = true

Foo(
    wibble,
    wobble,
    wubble
)
```

```lua
-- brace_last_wrap = false

Foo(
    wibble,
    wobble,
    wubble)
```

#### `brace_pad`

Specifies which brace types should be padded on the inside with spaces. Padding only applies
to unwrapped ranges.

```lua
-- brace_pad = true

[ 1, 2, 3 ]
```

```lua
-- brace_pad = false

[1, 2, 3]
```

#### `comma_last`

Specifies which closing brace should be preceded with a comma when wrapping lines.

```lua
-- comma_last = true

[
    1,
    2,
    3,
]

-- comma_last = false

[
    1,
    2,
    3
]
```

#### `comma_prefix`

Specifies if the argument comma delimiter should be placed before arguments.

```lua
-- comma_prefix = true

Foo(
    wibble
    , wobble
    , wubble
)
```

```lua
-- comma_prefix = false

Foo(
    wibble,
    wobble,
    wubble
)
```

#### `comma_prefix_indent`

Specifies if the first argument should be indented when used in conjunction with `comma_prefix`.

```lua
-- comma_prefix_indent = true

Foo(
      wibble
    , wobble
    , wubble
)
```

```lua
-- comma_prefix_indent = false

Foo(
    wibble
    , wobble
    , wubble
)
```

#### `fit_cols`

Maximum line width for `ArgonautFit`. When `0`, `'textwidth'` is used, or 79 columns if it is also `0`.

#### `limit_cols`

Limits the maximum number of columns to consider on each line of an argument range.

#### `limit_rows`

Limits the maximum number of rows to search and parse around the cursor.

#### `notify`

Explains with a warning why a command left the text unchanged, for example because the range
contains a comment or exceeds `limit_rows`.

## Commands

Commands are not mapped by default; an example set of bindings is shown below:

```lua
vim.keymap.set('n', '<leader>a', '<cmd>ArgonautToggle<cr>')
vim.keymap.set({'x', 'o'}, 'ia', '<cmd>ArgonautObject inner<cr>')
vim.keymap.set({'x', 'o'}, 'aa', '<cmd>ArgonautObject outer<cr>')
vim.keymap.set({'x', 'o', 'n'}, '<leader>n', '<cmd>ArgonautObject next<cr>')
vim.keymap.set({'x', 'o', 'n'}, '<leader>p', '<cmd>ArgonautObject previous<cr>')
vim.keymap.set('n', '<leader>>', '<cmd>ArgonautSwap next<cr>')
vim.keymap.set('n', '<leader><', '<cmd>ArgonautSwap previous<cr>')
```

`<cmd>` mappings keep Visual mode, so moving to the next or previous argument extends the
selection. Mappings using `:<c-u>` also work, but leave Visual mode. Counts given to mappings
are passed to `ArgonautObject` and `ArgonautSwap`.

#### `ArgonautToggle`

Wraps or unwraps the brace range containing the cursor.

#### `ArgonautReflow`

Reformats a brace range according to the active configuration.

#### `ArgonautFit`

Unwraps a brace range if the result fits within `fit_cols`, and wraps it otherwise.

#### `ArgonautObject [mode]`

Several text objects are supported; an object mode must be passed to this command as an argument.

*   `inner`: selects argument text not including the comma and any padding
*   `outer`: selects argument text including the comma and any padding
*   `previous`: moves cursor to the previous argument
*   `next`: moves cursor to the next argument
*   `beginning`: moves cursor to the beginning of the argument
*   `end`: moves cursor to the end of the argument

A count extends `inner` and `outer` over following arguments and repeats `previous` and `next`.

#### `ArgonautSwap [direction]`

Swaps the argument under the cursor with the `next` or `previous` argument, keeping the cursor
on the moved argument. A count moves the argument several places. Surrounding text and layout
are preserved.

#### `ArgonautInspect`

Inspect the parsing and picking state for a brace range (development feature).

## Parsing

String and comment detection uses Vim syntax highlighting, or treesitter highlight
captures when treesitter highlighting is active for the buffer. Enable one of them and set
the buffer's file type so delimiters inside strings are recognized correctly. When a
treesitter parser is available, it decides whether angle brackets are generics or comparison
operators; otherwise they are treated as braces unless they form operators such as `<=` or `->`.
Ranges containing comments, malformed nested braces, empty arguments (except a trailing
comma), or arguments spanning lines outside nested ranges are left unchanged. Reflow
preserves the wrapping of nested ranges.

## Tests

Run the regression suite from the repository root with Neovim (`NVIM_BIN` selects the binary):

```sh
make test
```

The suite runs in CI against Neovim 0.9, 0.10, stable, and nightly.

## Demo

The GIF above is rendered from `demo/argonaut.cast`. `make demo` updates both: `demo/record.py`
types into Neovim in a pseudo-terminal and records it, then [agg](https://github.com/asciinema/agg)
(`AGG=/path/to/agg`) renders the GIF. It needs Python's `pyte`. Keep the terminal 80 columns wide
so GitHub does not scale the GIF down.
