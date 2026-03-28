local logger = require 'cord.api.log'
local uv = vim.loop or vim.uv

local M = {}

local SOCKET_PATH = '/tmp/discord-ipc-0'
local WINDOWS_PIPE = '//./pipe/discord-ipc-0'

function M.is_wsl()
  return require('cord.core.util').get_os().wsl
end

function M.check_dependencies()
  local has_socat = vim.fn.executable 'socat' == 1
  local has_npiperelay = vim.fn.executable 'npiperelay.exe' == 1

  if not has_socat and not has_npiperelay then
    return false, '`socat` and `npiperelay.exe` are required for WSL2 Discord IPC bridge'
  elseif not has_socat then
    return false, '`socat` is required for WSL2 Discord IPC bridge. Install with: sudo apt install socat'
  elseif not has_npiperelay then
    return false,
      '`npiperelay.exe` is required for WSL2 Discord IPC bridge. Download from: https://github.com/jstarks/npiperelay/releases'
  end

  return true, nil
end

function M.is_bridge_running()
  vim.fn.system 'pgrep -f "socat.*discord-ipc"'
  return vim.v.shell_error == 0
end

function M.ensure_bridge(config)
  if config.advanced.discord.wsl_bridge == false then return end
  if not M.is_wsl() then return end

  logger.debug 'WSL2 detected, checking Discord IPC bridge...'

  local ok, msg = M.check_dependencies()
  if not ok then
    logger.warn(msg)
    return
  end

  if M.is_bridge_running() then
    logger.debug 'WSL2 Discord IPC bridge is already running'
    return
  end

  local stat = uv.fs_stat(SOCKET_PATH)
  if stat then
    logger.debug 'Removing stale Discord IPC socket'
    vim.fn.delete(SOCKET_PATH)
  end

  logger.debug 'Spawning WSL2 Discord IPC bridge (socat + npiperelay)...'

  local handle, pid = uv.spawn('socat', {
    args = {
      'UNIX-LISTEN:' .. SOCKET_PATH .. ',fork',
      'EXEC:npiperelay.exe ' .. WINDOWS_PIPE,
    },
    detached = true,
    hide = true,
    stdio = { nil, nil, nil },
  }, function() end)

  if not handle then
    logger.warn('Failed to spawn WSL2 Discord IPC bridge: ' .. tostring(pid))
    return
  end

  handle:unref()
  M.socat_handle = handle

  logger.debug('WSL2 Discord IPC bridge spawned (pid: ' .. tostring(pid) .. ')')

  vim.wait(2000, function()
    return uv.fs_stat(SOCKET_PATH) ~= nil
  end, 50)

  if not uv.fs_stat(SOCKET_PATH) then
    logger.warn 'WSL2 Discord IPC bridge: socket did not appear in time'
  else
    logger.debug 'WSL2 Discord IPC bridge is ready'
  end
end

function M.cleanup()
  M.socat_handle = nil
end

return M
