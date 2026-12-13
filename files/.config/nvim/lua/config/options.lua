vim.g.mapleader = ","
vim.opt.fileencodings = "utf-8,cp932"
vim.opt.shell = "zsh"
vim.opt.termguicolors = true
vim.opt.mouse = "n"
vim.opt.ambiwidth = "single"
vim.opt.visualbell = true
vim.opt.hidden = true
vim.opt.modeline = true
vim.opt.number = false
vim.opt.expandtab = true
vim.opt.tabstop = 2
vim.opt.shiftwidth = 2
vim.opt.softtabstop = 2
vim.opt.autoindent = true
vim.opt.wrap = false
vim.opt.swapfile = false
vim.opt.backup = false
vim.opt.undofile = false
vim.opt.conceallevel = 0
vim.opt.concealcursor = nil
vim.opt.laststatus = 3
vim.opt.completeopt = "menuone,noselect,noinsert"
vim.opt.scrolloff = 5
vim.opt.history = 100
vim.opt.wildmenu = true
vim.opt.wildmode = "longest:full,full"
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.list = true
vim.opt.listchars = "tab:>─,trail:_"
vim.opt.whichwrap = "b,s,h,l,<,>,[,]"
vim.opt.backspace = "indent,eol,start"
vim.opt.wildoptions = "pum"
vim.opt.showtabline = 0
vim.opt.switchbuf = "split"
vim.opt.updatetime = 300
vim.opt.cursorline = false
vim.opt.signcolumn = "yes"
vim.opt.fillchars = 'fold:-,eob: '
-- 開いた状態で始める。foldmethod は treesitter の起動時に決める (plugins/init.lua)
vim.opt.foldcolumn = '0'
vim.opt.foldlevel = 99
vim.opt.foldlevelstart = 99
vim.opt.foldenable = true
vim.opt.foldtext = '' -- 折り畳んだ行をシンタックスハイライト付きで表示

-- https://github.com/vscode-neovim/vscode-neovim/issues/2507#issuecomment-3059712058
if vim.g.vscode then
  vim.opt.cmdheight = 100
else
  -- メッセージ/cmdline の新UI (0.12+, experimental)。"Press ENTER" が出なくなる
  -- 溢れたメッセージは g< で pager に出る
  pcall(function() require('vim._core.ui2').enable({}) end)
end

-- クリップボードへの書き込みを自前で行う。目的は次の 2 つ。
-- 1. ターミナルバッファから yank したとき、画面幅の折り返しで入った改行を取り除く。
-- 2. SSH 先と herdr の中では OSC 52 で手元の端末のクリップボードに書く。
-- clipboard=unnamedplus を設定していると (plugins/init.lua) 組み込みの自動検出が働かない。
-- SSH_TTY は tmux の update-environment の既定に含まれないので SSH_CONNECTION も見る。
-- herdr のペインの環境変数は herdr サーバー起動時のもので、SSH 越しに接続していても
-- SSH_CONNECTION があるとは限らない。OSC 52 なら herdr が操作中のクライアントに転送する。
local in_ssh = vim.env.SSH_TTY or vim.env.SSH_CONNECTION
local use_osc52 = in_ssh or vim.env.HERDR_ENV
-- ローカルの herdr では、他のアプリとやりとりできるように OSC 52 と併用する。
local use_wl = not in_ssh and vim.env.WAYLAND_DISPLAY
    and vim.fn.executable('wl-copy') == 1 and vim.fn.executable('wl-paste') == 1
if not vim.g.vscode and (use_osc52 or use_wl) then
  local osc52 = require('vim.ui.clipboard.osc52')
  local wl_args = { ['+'] = {}, ['*'] = { '--primary' } }

  -- OSC 52 での読み取りは端末や tmux が応答しないと待たされるので使わない。
  -- wl-paste で読めなければ、p では最後に yank した内容を返す。
  local cache = { ['+'] = { { '' }, 'v' }, ['*'] = { { '' }, 'v' } }

  -- 行の幅がちょうど端末の桁数なら、次の行は折り返しの続きとみなしてつなげる。
  -- 本当にその位置で改行されていた場合は誤判定になるが、諦めている。
  local function unwrap(lines, regtype)
    if vim.bo.buftype ~= 'terminal' or regtype:sub(1, 1) == '\22' then return lines end
    -- signcolumn などがあると、端末の桁数はその分だけウィンドウ幅より狭い。
    local win = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
    local width = win.width - win.textoff
    local res, continued = {}, false
    for _, line in ipairs(lines) do
      -- 行単位の yank では末尾に空文字列が付く。それを含め、空行はつなげない。
      if continued and line ~= '' then
        res[#res] = res[#res] .. line
      else
        table.insert(res, line)
      end
      continued = vim.fn.strdisplaywidth(line) >= width
    end
    return res
  end

  local function copy(reg)
    local send = osc52.copy(reg)
    return function(lines, regtype)
      lines = unwrap(lines, regtype)
      cache[reg] = { lines, regtype }
      if use_wl then
        -- wl-copy は裏に残り続けるので、出力をパイプにすると wait が終わらない。
        vim.system(vim.list_extend({ 'wl-copy' }, wl_args[reg]), {
          stdin = table.concat(lines, '\n'),
          stdout = false,
          stderr = false,
        }):wait(1000)
      end
      if use_osc52 then send(lines) end
    end
  end

  local function paste(reg)
    return function()
      if not use_wl then return cache[reg] end
      local res = vim.system(vim.list_extend({ 'wl-paste', '--no-newline' }, wl_args[reg])):wait(1000)
      if res.code ~= 0 or res.stdout == table.concat(cache[reg][1], '\n') then
        return cache[reg]
      end
      local lines = vim.split(res.stdout, '\n', { plain = true })
      return { lines, #lines > 1 and lines[#lines] == '' and 'V' or 'v' }
    end
  end

  vim.g.clipboard = {
    -- 'OSC 52' ちょうどだと yanky.nvim が + を使わなくなるので避ける。
    name = not use_osc52 and 'wl-clipboard' or use_wl and 'OSC 52 + wl-clipboard' or 'OSC 52 (copy only)',
    copy = { ['+'] = copy('+'), ['*'] = copy('*') },
    paste = { ['+'] = paste('+'), ['*'] = paste('*') },
  }
end

-- 1. 外部でファイルが変更されたら自動的に読み込み直す（未保存の変更がない場合）
vim.opt.autoread = true

-- 2. 様々なアクションのタイミングで、ファイルの変更状態をチェック（checktime）する
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold", "CursorHoldI" }, {
  pattern = "*",
  callback = function()
    -- コマンドラインモードでは実行しない
    if vim.fn.mode() ~= 'c' then
      vim.cmd("checktime")
    end
  end,
})

-- 3. 自動リロードされた時に通知を出す
vim.api.nvim_create_autocmd("FileChangedShellPost", {
  pattern = "*",
  callback = function()
    vim.api.nvim_echo({ { "File changed on disk. Buffer reloaded.", "WarningMsg" } }, false, {})
  end,
})

-- EditorConfig は本体組み込み (0.9+) を使う。組み込みは max_line_length を
-- textwidth に反映するだけなので、editorconfig-vim の
-- max_line_indicator = 'exceeding' 相当 (上限を超えた部分を ColorColumn で塗る) を足す。
do
  local ec = require('editorconfig')
  local orig = ec.properties.max_line_length
  ec.properties.max_line_length = function(bufnr, val, opts)
    orig(bufnr, val, opts)
    vim.b[bufnr].editorconfig_max_line_length = vim.bo[bufnr].textwidth
  end
  local function update_match()
    if vim.w.editorconfig_exceeding_match then
      pcall(vim.fn.matchdelete, vim.w.editorconfig_exceeding_match)
      vim.w.editorconfig_exceeding_match = nil
    end
    local n = vim.b.editorconfig_max_line_length
    if n and n > 0 then
      vim.w.editorconfig_exceeding_match = vim.fn.matchadd('ColorColumn', '\\%' .. (n + 1) .. 'v.\\+', 100)
    end
  end
  vim.api.nvim_create_autocmd({ 'BufWinEnter', 'WinEnter', 'BufEnter' }, {
    group = vim.api.nvim_create_augroup('editorconfig_exceeding', {}),
    callback = update_match,
  })
end

-- 保存時に親ディレクトリが無ければ作る (automkdir.nvim 相当)
vim.api.nvim_create_autocmd('BufWritePre', {
  group = vim.api.nvim_create_augroup('auto_mkdir', {}),
  callback = function(args)
    if vim.bo[args.buf].buftype ~= '' or args.match:match('^%w[%w+.-]*://') then return end
    local dir = vim.fs.dirname(vim.fs.abspath(args.match))
    if not vim.uv.fs_stat(dir) then vim.fn.mkdir(dir, 'p') end
  end,
})
