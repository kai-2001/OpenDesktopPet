# 擴充功能

擴充功能是可選的附加程式，用詳細面板的「擴充」分頁匯入，沒有匯入的人完全不受影響。擴充功能由系統匣常駐的外殼執行，所以「關閉桌寵」之後仍會繼續運作；在系統匣選「退出」才會停止。

> 擴充功能是程式碼，權限和桌寵相同，可以讀寫檔案、連上網路。只安裝你信任來源的檔案。

## 安裝與設定

1. 下載擴充功能的 `.zip`（官方擴充功能放在 GitHub Release 的附件）。
2. 開啟詳細面板 →「擴充」→「匯入擴充功能」，選擇 zip 並確認安裝。
3. 在清單選擇擴充功能，填好下方設定後按「儲存設定」。
4. 打開「啟用」。

- 密碼類的欄位用 Windows DPAPI 加密保存，只有同一個 Windows 帳號能解開；儲存後不會再顯示，欄位留空表示不變更。
- 設定與密碼存在 `%APPDATA%\Godot\app_userdata\Open Desktop Pet\extensions\<ID>\data\`，更新擴充功能時保留，移除時一起刪除。
- 正在執行的擴充功能更新後，要重新啟動桌寵（系統匣「退出」再開啟）才會套用新版本。

## 網路自動登入（`network_login`）

適用於需要在網頁登入畫面輸入帳號密碼才能上網、而且會定時要求重新登入的網路（例如醫院、學校的院內網路）。登入畫面有驗證碼時無法使用。使用前請確認所屬單位允許自動登入。

### 運作方式

- 每 60 秒向 `http://www.msftconnecttest.com/connecttest.txt` 確認網路（Windows 本身也用這個網址判斷是否連上網際網路）。
- 收到預期內容表示網路正常；被導向「登入畫面網域」表示需要登入；導向其他網域（例如家裡或咖啡店的登入頁）一律不處理。
- 需要登入時，像瀏覽器一樣先開啟登入頁，取得頁面給的登入權杖（網址中的 token）和 cookie，再把帳號密碼送到登入表單指定的網址。登入頁、跳轉與表單送出網址都必須在登入畫面網域上，否則不送。
- 登入後幾秒再確認一次，成功時桌寵說「網路已重新登入」。連續失敗會拉長重試間隔（最長 30 分鐘），第 3 次失敗時提醒一次，避免帳號因密碼錯誤被鎖。
- 診斷紀錄寫在 `%TEMP%\OpenDesktopPet-network-login.log`，只記錄狀態，不記錄帳號密碼。

### 怎麼找到要填的內容

1. 出現登入畫面時先不要登入，按 F12 開啟開發者工具，切到「網路（Network）」分頁並勾選「保留記錄（Preserve log）」。
2. 照平常輸入帳號密碼登入。
3. 在清單中找方法（Method）是 POST 的登入請求，點開：
   - **登入畫面網域**：「標頭（Headers）」中 Request URL 的網域，有連接埠時一起填，例如 `login.example.org:6082`。
   - **表單欄位**：「酬載（Payload）」的 Form Data 按「檢視原始碼（view source）」，把帳號和密碼的值換成 `{username}`、`{password}`；同一個值出現多次就每處都換。例如 `inputStr=&escapeUser={username}&preauthid=&user={username}&passwd={password}&ok=Login`。可以直接貼上已編碼的內容（如 `%E7%99%BB%E5%85%A5`）。
4. 填入帳號與密碼，儲存並啟用。

請把帳號和密碼的值換成代號後再分享表單內容；Payload 與 cookie 裡的值不要貼到公開的地方。

登入畫面需要驗證碼，或用瀏覽器才能執行的程式產生欄位值時無法使用。

## 製作擴充功能

擴充功能的 zip 根目錄只能有兩個檔案：

- `extension.pck`：Godot 4.6 匯出的資源包，程式放在 `res://extensions/<ID>/` 底下。
- `extension.json`：

```json
{
	"id": "my_extension",
	"name": "顯示名稱",
	"version": "1.0.0",
	"api_version": 1,
	"min_app_version": "0.16.0",
	"entry": "res://extensions/my_extension/main.gd",
	"settings": [
		{"key": "server", "label": "伺服器", "type": "text", "placeholder": "example.org"},
		{"key": "token", "label": "權杖", "type": "secret"}
	]
}
```

- `id`：小寫英文字母開頭，接小寫英文字母、數字或底線，共 2–40 字。
- `entry`：必須在 `res://extensions/<ID>/` 底下，腳本要 `extends Node`。
- `settings`：最多 20 個欄位，`type` 只能是 `text` 或 `secret`。
- 桌寵載入資源包時不允許覆蓋桌寵本身的檔案。
- 擴充功能自己的腳本之間用 `preload("res://extensions/<ID>/xxx.gd")` 引用，不能用自己定義的 `class_name`：匯出版只認得桌寵打包時登記的類別名稱。

進入點腳本可以實作：

| 方法 | 何時呼叫 |
|---|---|
| `activate(context)` | 啟用時 |
| `settings_changed()` | 使用者在「擴充」分頁儲存設定後 |
| `deactivate()` | 停用、移除或桌寵退出時 |

`context` 提供：

| 成員 | 用途 |
|---|---|
| `extension_id` | 擴充功能 ID |
| `say(text)` | 讓桌寵說話（桌寵關閉時略過） |
| `get_setting(key, default)`／`set_setting(key, value)` | 讀寫自己的設定 |
| `read_secret(key)`／`write_secret(key, value)`／`has_secret(key)` | 讀寫加密保存的密碼 |
