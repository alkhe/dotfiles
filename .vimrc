" ~/.vimrc -- shared by Vim 9 and Neovim (~/.config/nvim/init.vim links here).
" Plugins are managed by dein.vim in ~/.vim/bundles.
" Anything Neovim-only is wrapped in has('nvim').

" ============================================================================
" Startup
" ============================================================================

" evim brings its own setup.
if v:progname =~? 'evim'
  finish
endif

if &compatible
  set nocompatible
endif

" Vim: adopt the Neovim defaults this config relies on.
if !has('nvim')
  set encoding=utf-8
  set autoindent autoread hidden smarttab wildmenu
  set laststatus=2 display=lastline belloff=all
  set ttimeout ttimeoutlen=50
  set nrformats-=octal
  " The automatic engine choice makes Vim's TypeScript syntax exceed
  " 'redrawtime' (highlighting gets switched off); NFA is fast enough.
  set regexpengine=2
endif

" ============================================================================
" Plugins (dein.vim)
"   Update:  :call dein#update()
"   Clean:   :call map(dein#check_clean(), "delete(v:val, 'rf')")
"            :call dein#recache_runtimepath()
" ============================================================================

" Fetch dein itself on a fresh machine (a second or two; the rest of the
" plugins install in the background, below).
let s:dein_base = expand('~/.vim/bundles')
let s:dein_dir = s:dein_base . '/repos/github.com/Shougo/dein.vim'
if !isdirectory(s:dein_dir)
  echo 'Installing dein.vim...'
  let s:out = system('git clone --quiet https://github.com/Shougo/dein.vim '
        \ . shellescape(s:dein_dir))
  if v:shell_error
    echoerr 'Could not clone dein.vim: ' . s:out
    finish
  endif
endif
execute 'set runtimepath^=' . fnameescape(s:dein_dir)

call dein#begin(s:dein_base)
call dein#add(s:dein_dir)

" Editing
call dein#add('tpope/vim-rsi')                    " readline keys in insert/cmdline

" Interface
call dein#add('joshdick/onedark.vim')
call dein#add('vim-airline/vim-airline')
call dein#add('vim-airline/vim-airline-themes')
call dein#add('airblade/vim-gitgutter')           " git change signs
call dein#add('christoomey/vim-tmux-navigator')   " move across vim splits and tmux panes

" Code intelligence: coc talks to language servers, ALE runs linters/fixers
" and displays every problem, including coc's.
call dein#add('neoclide/coc.nvim', { 'rev': 'release' })
call dein#add('dense-analysis/ale')

" Neovim only
if has('nvim')
  call dein#add('folke/snacks.nvim')              " UI helpers; claudecode uses its terminal
  call dein#add('coder/claudecode.nvim')          " Claude Code integration
endif

" Per project: uncomment while needed.
" call dein#add('nvim-treesitter/nvim-treesitter')
" call dein#add('github/copilot.vim')
"
" call dein#add('tyrannicaltoucan/vim-quantum')   " (see g:quantum_black)
" call dein#add('tyrannicaltoucan/vim-deep-space')
" call dein#add('rakr/vim-two-firewatch')
"
" call dein#add('pangloss/vim-javascript')
" call dein#add('posva/vim-vue')
" call dein#add('digitaltoad/vim-pug')
" call dein#add('wavded/vim-stylus')
" call dein#add('reasonml-editor/vim-reason-plus')
" call dein#add('rescript-lang/vim-rescript')
" call dein#add('rust-lang/rust.vim')
" call dein#add('vim-crystal/vim-crystal')
" call dein#add('zah/nim.vim')
" call dein#add('TovarishFin/vim-solidity')
" call dein#add('justinmk/vim-syntax-extra')      " C, bison, flex

call dein#end()

" Vim and Neovim each keep their own merged plugin cache, built after an
" install; when the other editor did the installing, build this one's now.
if !dein#check_install()
      \ && empty(glob(dein#util#_get_runtime_path() . '/*', 1, 1))
  call dein#recache_runtimepath()
endif

" Install plugins added above in the background once the editor is up: an
" install started during startup blocks it until done. They load on the next
" start; settings below skip plugins that aren't there yet.
let g:dein#install_progress_type = 'floating'
function! s:InstallPlugins() abort
  call dein#install()
  call timer_start(500, function('s:InstallDone'), {'repeat': -1})
endfunction
function! s:InstallDone(timer) abort
  if !empty(dein#install#_get_context())   " still installing
    return
  endif
  call timer_stop(a:timer)
  let failed = dein#get_failed_plugins()
  if empty(failed)
    echomsg 'Plugins installed. Restart to load them.'
  else
    echohl ErrorMsg
    echomsg 'Plugins failed to install: ' . join(failed, ', ')
          \ . '. See :messages; retry with :call dein#install()'
    echohl None
  endif
endfunction
augroup vimrc_dein
  autocmd!
  if dein#check_install()
    autocmd VimEnter * ++once call s:InstallPlugins()
  endif
augroup END

filetype plugin indent on
syntax enable

" ============================================================================
" Plugin settings
" ============================================================================

if has('nvim')
  " No remote-plugin providers needed (coc ships its own node client).
  let g:loaded_python3_provider = 0
  let g:loaded_ruby_provider = 0
  let g:loaded_node_provider = 0
  let g:loaded_perl_provider = 0

  " (pcall: skip plugins that aren't installed yet.)
  lua local ok, m = pcall(require, 'snacks'); if ok then m.setup({}) end
  lua local ok, m = pcall(require, 'claudecode'); if ok then m.setup({}) end

  " :ClaudeCode shows the file it was opened from in Claude's native
  " "[In <file>]" indicator. The plugin only reports the cursor when it moves,
  " so a freshly launched Claude would see nothing until you returned to the
  " file; this re-sends the file's cursor/selection shortly after Claude
  " reports it is ready (its "ide_connected" notification).
  lua << trim EOF
    local ok, claudecode = pcall(require, 'claudecode')
    if not ok then return end
    local terminal = require('claudecode.terminal')
    local selection = require('claudecode.selection')
    local server = require('claudecode.server.init')
    local pending, on_ready

    local function send_pending()
      if pending then selection.send_selection_update(pending) end
      pending = nil
    end

    -- (Re)install the hook; the plugin rebuilds its handlers if its server restarts.
    local function hook_ready()
      local handlers = server.state.handlers
      if not handlers or (on_ready and handlers.ide_connected == on_ready) then return end
      local previous = handlers.ide_connected
      on_ready = function(client, params)
        if previous then previous(client, params) end
        -- Claude ignores selections sent the instant it connects; 100ms
        -- was reliable in testing, 200ms leaves margin.
        vim.defer_fn(send_pending, 200)
      end
      handlers.ide_connected = on_ready
    end

    vim.api.nvim_create_user_command('ClaudeCode', function(opts)
      local from_file = vim.bo.buftype == '' and vim.api.nvim_buf_get_name(0) ~= ''
      if from_file then
        -- Connected: sends now if the file/cursor changed. Otherwise: keep it
        -- for when Claude is ready.
        selection.update_selection()
        if not claudecode.is_claude_connected() then
          pending = selection.get_latest_selection()
          hook_ready()
        end
      end
      terminal.simple_toggle({}, opts.args ~= '' and opts.args or nil)
    end, { nargs = '*', force = true, desc = 'Toggle Claude Code; show it the current file' })
  EOF
endif

" coc: language servers (completion, hover, go-to, rename, code actions).
" Extensions: :CocInstall coc-tsserver ...   Settings: :CocConfig
let g:coc_config_home = expand('~/.config/nvim')   " same settings in Vim
let g:coc_global_extensions = ['coc-tsserver', '@yaegassy/coc-ty', 'coc-julia']
" ALE: linters and fixers that aren't language servers. coc-settings.json
" has "diagnostic.displayByAle", so coc's diagnostics show through ALE too.
let g:ale_disable_lsp = 1        " coc is the only LSP client
let g:ale_linters_explicit = 1   " run only the linters listed here
let g:ale_linters = {
\   'javascript': ['eslint'],
\   'typescript': ['eslint'],
\   'typescriptreact': ['eslint'],
\   'vue': ['eslint'],
\   'python': ['ruff'],
\   'sh': ['shellcheck'],
\ }
let g:ale_fixers = {
\   'javascript': ['prettier', 'eslint'],
\   'typescript': ['prettier', 'eslint'],
\   'typescriptreact': ['prettier', 'eslint'],
\   'vue': ['prettier', 'eslint'],
\   'css': ['prettier'],
\   'scss': ['prettier'],
\   'json': ['prettier'],
\   'markdown': ['prettier'],
\   'python': ['ruff', 'ruff_format'],
\ }

" Keep <C-c> as Esc in SQL files (the sql ftplugin binds it by default).
let g:ftplugin_sql_omni_key = '<C-j>'

" Highlight fenced code blocks in Markdown.
let g:markdown_fenced_languages = ['html', 'python', 'js=javascript', 'ts=typescript']

" For vim-quantum:
" let g:quantum_black = 1

" ============================================================================
" Options
" ============================================================================

" Display
set number ruler showcmd
set signcolumn=yes                         " room for git and ALE signs, no jitter
set list listchars=tab:>\ ,trail:-,nbsp:+   " Neovim's default; Vim's marks every EOL
set hlsearch incsearch

" Editing
set tabstop=2 softtabstop=2 shiftwidth=2 expandtab
set backspace=indent,eol,start
set whichwrap+=<,>,h,l,[,]                 " h/l and arrows wrap across lines
set history=10000                          " Neovim's default, Vim's max
set nobackup                               " use git instead
set updatetime=300                         " CursorHold delay: git signs, coc (default 4s)
if !has('nvim')
  " Keep swap files out of project (and iCloud) folders, like Neovim does.
  call mkdir(expand('~/.vim/swap'), 'p')
  set directory=~/.vim/swap//
endif
if has('langmap') && exists('+langnoremap')
  set langnoremap
endif

" Mouse
if has('mouse')
  set mouse=a
  if exists('&ttymouse')
    set ttymouse=sgr                       " Vim in tmux: clicks past column 223
  endif
endif

" ============================================================================
" Colors
" ============================================================================

if exists('+termguicolors')
  " Vim only knows the truecolor escapes for xterm; spell them out for tmux.
  if !has('nvim') && empty(&t_8f)
    let &t_8f = "\<Esc>[38;2;%lu;%lu;%lum"
    let &t_8b = "\<Esc>[48;2;%lu;%lu;%lum"
  endif
  set termguicolors
endif

" Type annotations: punctuation and module prefixes (np., fs.) dimmed so the
" annotated names stand out; the type names themselves stay onedark yellow.
" TypeScript's syntax already marks types; the Python groups and the
" TypeScript prefix group are defined in the Autocommands section.
function! s:DimAnnotations() abort
  highlight AnnotationDim guifg=#7f848e ctermfg=245
  let dim = ['pythonParamAnnotation', 'pythonReturnAnnotation', 'pythonVarAnnotation',
        \ 'typescriptTypePrefix']
  for name in ['TypeAnnotation', 'TypeArguments', 'TypeBrackets', 'Constraint',
        \ 'TypeQuery', 'Union', 'TupleType']
    call add(dim, 'typescript' . name)
  endfor
  let type = ['pythonType', 'typescriptTypeReference',
        \ 'typescriptPredefinedType', 'typescriptTypeParameter']
  for group in dim
    execute 'highlight! link' group 'AnnotationDim'
  endfor
  for group in type
    execute 'highlight! link' group 'Type'
  endfor
  " onedark colors TypeScript parameter lists like types (yellow); keep the
  " parameter names plain, as in Python.
  highlight! link typescriptCall Normal
endfunction

" Darken onedark's background to match the tmux status bar; dim annotations.
augroup vimrc_colors
  autocmd!
  autocmd ColorScheme onedark highlight Normal guibg=#212121
  autocmd ColorScheme * call s:DimAnnotations()
augroup END

let g:airline_theme = 'onedark'
try
  colorscheme onedark
catch /^Vim\%((\a\+)\)\=:E185:/   " not installed yet
endtry
" highlight Pmenu guibg=#d7e5dc gui=NONE    " lighter coc popup

" ============================================================================
" Mappings
" ============================================================================

" No arrow keys.
noremap  <Up>    <Nop>
noremap  <Down>  <Nop>
noremap  <Left>  <Nop>
noremap  <Right> <Nop>
inoremap <Up>    <Nop>
inoremap <Down>  <Nop>
inoremap <Left>  <Nop>
inoremap <Right> <Nop>

" Move between splits. tmux-navigator replaces these in normal mode
" (crossing into tmux panes); these remain for visual/operator-pending.
noremap <C-h> <C-w>h
noremap <C-j> <C-w>j
noremap <C-k> <C-w>k
noremap <C-l> <C-w>l

" j/k move by screen row; H/J/K/L move in larger steps.
noremap j gj
noremap k gk
noremap H 6h
noremap J 3gj
noremap K 3gk
noremap L 6l

" Y yanks the whole line.
nnoremap Y yy
" <C-c> acts as a full Esc (fires InsertLeave, etc.).
noremap <C-c> <Esc>
" Q formats instead of entering Ex mode.
map Q gq
" <C-u> in insert mode can be undone.
inoremap <C-U> <C-G>u<C-U>
" <C-S-t> toggles tab style (inside tmux this needs extended-keys).
noremap <C-S-t> :call TabToggle()<CR>

" Code intelligence. Keys follow Neovim's built-in LSP defaults (gr*, [d, ]d)
" so they are the same in both editors.
nmap <silent> gd  <Plug>(coc-definition)
nmap <silent> grt <Plug>(coc-type-definition)
nmap <silent> gri <Plug>(coc-implementation)
nmap <silent> grr <Plug>(coc-references)
nmap <silent> grn <Plug>(coc-rename)
nmap <silent> gra <Plug>(coc-codeaction-cursor)
" Hover docs (K is taken by fast movement above).
nnoremap <silent> gh :call CocActionAsync('doHover')<CR>
" Previous/next problem from any source; fix the file with ALE's fixers.
nmap <silent> [d <Plug>(ale_previous_wrap)
nmap <silent> ]d <Plug>(ale_next_wrap)
nmap <silent> <Leader>f <Plug>(ale_fix)

" :w!! writes as root (Vim only: Neovim can't prompt for the password).
if !has('nvim')
  cnoremap w!! w !sudo tee > /dev/null %
endif

" ============================================================================
" Functions and commands
" ============================================================================

" Python type annotations as syntax groups (Vim's python syntax has none):
" parameters inside def (...), return types after ->, and annotated
" assignments such as `x: int = 1`. Brackets nest, so `dict[str, int]` is one
" annotation. Colored by s:DimAnnotations().
function! s:PythonAnnotations() abort
  " (contains=TOP,x means "top-level items except x", hence containedin=.)
  " matchgroup keeps the parens out of the region body, so pythonDefNested
  " can't claim the opening one.
  syntax region pythonDefParams transparent matchgroup=pythonDefParen
        \ start=/\%(\<def\s\+\h\w*\s*\)\@<=(/ end=/)/
        \ contains=TOP,pythonVarAnnotation
  syntax region pythonDefNested transparent contained start=/(/ end=/)/
        \ containedin=pythonDefParams,pythonDefNested contains=TOP,pythonVarAnnotation
  " name: Type, where name follows '(' or ',' or starts the line (not lambda x:).
  syntax region pythonParamAnnotation contained containedin=pythonDefParams
        \ start=/\%(\%(^\|[(,]\)\s*\**\h\w*\s*\)\@<=:/ end=/\ze\s*\%([,=)#]\|$\)/
        \ contains=pythonAnnotationNested
  syntax region pythonAnnotationNested transparent contained
        \ start=/\[/ end=/\]/ contains=pythonAnnotationNested
  syntax match pythonReturnAnnotation /->[^:]\+/
  syntax match pythonVarAnnotation
        \ /\%(^\s*\%(\%(else\|try\|finally\|except\)\>\)\@!\h\w*\%(\.\h\w*\)*\s*\)\@<=:\s*[^=#]*[^=# ]/
  " A whole name not followed by '.' is the type itself (np.int64 -> int64).
  " It joins python.vim's pythonType group (colored Type), which python.vim's
  " catch-all rules (.attribute, f-string fields, ...) already exclude.
  " containedin= rather than contains= so python.vim's own pythonType rule
  " (any identifier) stays out of annotations.
  syntax match pythonType /\<\h\w*\>\%(\s*\.\)\@!/ contained containedin=pythonParamAnnotation,pythonAnnotationNested,pythonReturnAnnotation,pythonVarAnnotation
endfunction

" Toggle between 2-space soft tabs and 4-wide hard tabs.
function! TabToggle() abort
  if &expandtab
    set noexpandtab tabstop=4 shiftwidth=4
  else
    set expandtab tabstop=2 shiftwidth=2
  endif
endfunction

" :DiffOrig shows unsaved changes against the file on disk.
if !exists(':DiffOrig')
  command DiffOrig vert new | set buftype=nofile | read ++edit # | 0d_
        \ | diffthis | wincmd p | diffthis
endif

" ============================================================================
" Autocommands
" ============================================================================

augroup vimrc
  autocmd!

  " *.lm files are JavaScript.
  autocmd BufNewFile,BufRead *.lm set filetype=javascript

  " Mark Python type annotations (see s:PythonAnnotations), and split the
  " prefix (fs.) off qualified TypeScript types (fs.Stats).
  autocmd Syntax python call s:PythonAnnotations()
  autocmd Syntax typescript,typescriptreact syntax match typescriptTypePrefix
        \ /\K\k*\./ contained containedin=typescriptTypeReference

  " autocmd FileType text setlocal textwidth=80

  " Reopen files at the last cursor position (not for commit messages).
  autocmd BufReadPost *
        \ if line("'\"") >= 1 && line("'\"") <= line('$') && &filetype !~# 'commit'
        \ |   execute "normal! g`\""
        \ | endif
augroup END
