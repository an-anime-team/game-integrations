-- fpsunlock manager
-- Copyright (C) 2026 TheSast
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the “Software”), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
-- Original tool: https://codeberg.org/mkrsym1/fpsunlock
-- licensed under MIT

local DOWNLOAD_INFO = {
		url = "https://codeberg.org/mkrsym1/fpsunlock/releases/download/v1.2.4/fpsunlock.exe",
		size = 19968,
		hash = "blake3:jivdcb3pevqembq32brr2nvhbnya7d6d2zjri5uudlue7qgx6vva====",
}

local DATA_DIR: string = path.persist_dir("genshin-fpsunlock")

local BINARY_PATH: string = path.join(DATA_DIR, "fpsunlock.exe")

return function(binary_path: string?)
		local binary_path: string = binary_path or BINARY_PATH

		local verifier = import("verifier")

		return {
				path = clone(binary_path),

				-- Download fpsunlock binary. Overwrite existing binary if it's
				-- available.
				download = function(updater: (current: number, total: number) -> ())
						local downloader_handle = downloader.create()

						local task_handle = downloader.download(downloader_handle, {
								url = DOWNLOAD_INFO.url,
								output_file = binary_path,
								continue_download = false,
								on_update = updater,
						})

						downloader.wait(task_handle)
						downloader.close(downloader_handle)

						if
								not verifier({
										path = binary_path,
										size = DOWNLOAD_INFO.size,
										hash = DOWNLOAD_INFO.hash,
								}):await()
						then
								fs.remove_file(binary_path):await()

								error("downloaded fpsunlock binary has invalid hash")
						end
				end,

				-- Verify installed fpsunlock binary.
				verify = function(): boolean
						return verifier({
								path = binary_path,
								size = DOWNLOAD_INFO.size,
								hash = DOWNLOAD_INFO.hash,
						}):await()
				end,
		}
end
