---@meta

-- All user-facing option fields are optional: setup() deep-merges partial
-- tables with the defaults, so the resolved config always has every field.

---@class IterStatusOptions
---@field style? 'sidebar'|'drawer' Where `:Iter` shows the status: a sidebar at the tab's left edge, or a float at the bottom of the window

---@class IterDrawerOptions
---@field height? number Fraction of the pane height, in (0, 1]
---@field zindex? integer
---@field breakpoint? integer Drawer width below which the columns stack
---@field commits? integer Recent commits the status lists, drawer and sidebar alike, 0 hides them

---@class IterReviewOptions
---@field tree_width? integer|'auto' Columns of the file trees of the review, the status sidebar and the commits tab: 'auto' fits the longest name, a number of 10 or more is fixed
---@field tree_min_width? integer Least columns under `tree_width = 'auto'`, 10 or more
---@field tree_max_width? integer Most columns under `tree_width = 'auto'`, 10 or more; `tree_min_width` wins over it
---@field tree_counts? boolean Whether a Neovim session starts with line counts in the file trees

---@class IterPanelOptions
---@field padding_left? integer Empty cells before the text of the panel's rows, 0 or more
---@field padding_right? integer Empty cells between the last character of the panel's rows and its right edge, 0 or more

---@class IterDiffOptions
---@field expand_step? integer Hidden context lines revealed per expand
---@field syntax_max_lines? integer Files longer than this get no syntax
---@field word_diff? boolean
---@field layout? IterLayoutOption Diff layout a Neovim session starts in, 'auto' to follow the width
---@field split_breakpoint? integer Diff width from which 'auto' shows the diff side by side
---@field wrap? boolean Whether a Neovim session starts with long lines wrapped in the unified layout
---@field args? string[] Extra flags for every `git diff`, see the README for the allowed ones

---@class IterExportOptions
---@field intro? string Text placed after the sentence that opens the exported annotations
---@field approval? string Text placed after the sentence that opens the approval `H` hands back without annotations
---@field clear? IterClearOption Whether annotations that were copied or sent get cleared

---@alias IterClearOption
---| 'ask' # ask after each copy or send
---| 'always' # clear without asking
---| 'never' # keep them without asking

---@class IterAnnotateOptions
---@field side? 'left'|'right' Side of the window the sidebar opens on
---@field width? integer Columns of the sidebar, 10 or more
---@field review_breakpoint? integer Tab width from which the review's annotations sit right of the diff; below it they sit under the file tree; 0 = always right

---@class IterRefreshOptions
---@field poll_ms? integer

---@class IterConfirmOptions
---@field discard? boolean Ask before discarding changes
---@field ignore? boolean Ask before adding a path to .gitignore

---@class IterIconsOptions
---@field annotation? string Shown before each annotation, '' for none

---@alias IterLayoutOption 'unified'|'split'|'auto'

---@alias IterView 'drawer'|'tree'|'diff'|'annotate'|'annotation'|'help'|'picker'|'commits'

---@alias IterKeyValue string|string[]|false

---@class IterOptions
---@field status? IterStatusOptions
---@field drawer? IterDrawerOptions
---@field diff? IterDiffOptions
---@field review? IterReviewOptions
---@field panel? IterPanelOptions
---@field export? IterExportOptions
---@field annotate? IterAnnotateOptions
---@field refresh? IterRefreshOptions
---@field confirm? IterConfirmOptions
---@field icons? IterIconsOptions
---@field keys? table<IterView, table<string, IterKeyValue>>
---@field debug? boolean

---@class IterResolvedOptions
---@field status { style: 'sidebar'|'drawer' }
---@field drawer { height: number, zindex: integer, breakpoint: integer, commits: integer }
---@field diff { expand_step: integer, syntax_max_lines: integer, word_diff: boolean, layout: IterLayoutOption, split_breakpoint: integer, wrap: boolean, args: string[] }
---@field review { tree_width: integer|'auto', tree_min_width: integer, tree_max_width: integer, tree_counts: boolean }
---@field panel { padding_left: integer, padding_right: integer }
---@field export { intro: string, approval: string, clear: IterClearOption }
---@field annotate { side: 'left'|'right', width: integer, review_breakpoint: integer }
---@field refresh { poll_ms: integer }
---@field confirm { discard: boolean, ignore: boolean }
---@field icons { annotation: string }
---@field debug boolean

---@class IterConfig
---@field options IterResolvedOptions
---@field keys table<IterView, table<string, string[]>> Empty list: unmapped
---@field debug boolean Whether to write debug-level logs to the iter log file
