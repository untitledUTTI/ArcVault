use crate::cas::{CasPutResult, VaultStorage};
use crate::watcher::FolderWatcherState;
use serde::Serialize;
use std::fs;
use std::path::PathBuf;
use std::sync::Mutex;
use tauri::{AppHandle, State};

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RuntimeInfo {
    pub is_tauri: bool,
    pub platform: String,
    pub vault_dir: String,
    pub backup_dir: String,
}

pub struct AppState {
    pub storage: Mutex<VaultStorage>,
    pub watcher: FolderWatcherState,
}

#[tauri::command]
pub fn get_runtime_info(state: State<'_, AppState>) -> RuntimeInfo {
    let storage = state.storage.lock().unwrap();
    RuntimeInfo {
        is_tauri: true,
        platform: format!("Tauri 2.0 ({} / {})", std::env::consts::OS, std::env::consts::ARCH),
        vault_dir: storage.root_dir.to_string_lossy().to_string(),
        backup_dir: storage.backups_dir.to_string_lossy().to_string(),
    }
}

#[tauri::command]
pub fn cas_put_object(state: State<'_, AppState>, content: String) -> Result<CasPutResult, String> {
    let storage = state.storage.lock().unwrap();
    storage.put_text(&content)
}

#[tauri::command]
pub fn cas_get_object(state: State<'_, AppState>, hash: String) -> Result<String, String> {
    let storage = state.storage.lock().unwrap();
    storage.get_text(&hash)
}

#[tauri::command]
pub fn start_watch_folder(
    app: AppHandle,
    state: State<'_, AppState>,
    path: String,
) -> Result<String, String> {
    state.watcher.start(app, PathBuf::from(path))
}

#[tauri::command]
pub fn stop_watch_folder(state: State<'_, AppState>) -> String {
    state.watcher.stop();
    "已停止后台目录监听".into()
}

#[tauri::command]
pub fn write_exported_file(path: String, bytes: Vec<u8>) -> Result<(), String> {
    fs::write(path, bytes).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn write_exported_file_in_dir(
    dir: String,
    filename: String,
    bytes: Vec<u8>,
) -> Result<String, String> {
    let trimmed_dir = dir.trim();
    if trimmed_dir.is_empty() {
        return Err("导出目录不能为空".into());
    }
    let base_name = std::path::Path::new(&filename)
        .file_name()
        .and_then(|n| n.to_str())
        .map(|s| s.trim())
        .filter(|s| !s.is_empty() && *s != "." && *s != "..")
        .ok_or_else(|| "导出文件名无效".to_string())?;
    let dir_path = PathBuf::from(trimmed_dir);
    fs::create_dir_all(&dir_path).map_err(|e| e.to_string())?;
    let target = dir_path.join(base_name);
    fs::write(&target, bytes).map_err(|e| e.to_string())?;
    Ok(target.to_string_lossy().to_string())
}

#[tauri::command]
pub async fn pick_export_directory(
    app: AppHandle,
    initial_dir: Option<String>,
) -> Result<Option<String>, String> {
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        use tauri_plugin_dialog::DialogExt;
        let picked = tauri::async_runtime::spawn_blocking(move || {
            let mut dialog = app.dialog().file().set_title("选择导出目录");
            if let Some(dir) = initial_dir {
                let p = PathBuf::from(dir.trim());
                if p.exists() && p.is_dir() {
                    dialog = dialog.set_directory(p);
                }
            }
            dialog.blocking_pick_folder()
        })
        .await
        .map_err(|e| e.to_string())?;
        Ok(picked.map(|p| p.to_string()))
    }
    #[cfg(any(target_os = "android", target_os = "ios"))]
    {
        let _ = (app, initial_dir);
        Ok(None)
    }
}

#[tauri::command]
pub fn save_workspace_backup(
    state: State<'_, AppState>,
    content: String,
    scheduled: bool,
) -> Result<String, String> {
    let storage = state.storage.lock().unwrap();
    let latest_path = storage.save_workspace_state(&content)?;
    if scheduled {
        storage.write_scheduled_backup(&content, 20)
    } else {
        Ok(latest_path)
    }
}

#[tauri::command]
pub fn load_workspace_backup(state: State<'_, AppState>) -> Result<Option<String>, String> {
    let storage = state.storage.lock().unwrap();
    storage.load_workspace_state()
}

#[tauri::command]
pub fn open_backup_folder(state: State<'_, AppState>) -> Result<String, String> {
    let dir = {
        let storage = state.storage.lock().unwrap();
        fs::create_dir_all(&storage.backups_dir).map_err(|e| e.to_string())?;
        storage.backups_dir.clone()
    };

    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        #[cfg(target_os = "windows")]
        {
            std::process::Command::new("explorer")
                .arg(&dir)
                .spawn()
                .map_err(|e| e.to_string())?;
        }
        #[cfg(target_os = "macos")]
        {
            std::process::Command::new("open")
                .arg(&dir)
                .spawn()
                .map_err(|e| e.to_string())?;
        }
        #[cfg(all(unix, not(target_os = "macos")))]
        {
            std::process::Command::new("xdg-open")
                .arg(&dir)
                .spawn()
                .map_err(|e| e.to_string())?;
        }
    }

    Ok(dir.to_string_lossy().to_string())
}

#[tauri::command]
pub fn open_vault_folder(state: State<'_, AppState>) -> Result<String, String> {
    let dir = {
        let storage = state.storage.lock().unwrap();
        fs::create_dir_all(&storage.root_dir).map_err(|e| e.to_string())?;
        storage.root_dir.clone()
    };

    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        #[cfg(target_os = "windows")]
        {
            std::process::Command::new("explorer")
                .arg(&dir)
                .spawn()
                .map_err(|e| e.to_string())?;
        }
        #[cfg(target_os = "macos")]
        {
            std::process::Command::new("open")
                .arg(&dir)
                .spawn()
                .map_err(|e| e.to_string())?;
        }
        #[cfg(all(unix, not(target_os = "macos")))]
        {
            std::process::Command::new("xdg-open")
                .arg(&dir)
                .spawn()
                .map_err(|e| e.to_string())?;
        }
    }

    Ok(dir.to_string_lossy().to_string())
}

#[tauri::command]
pub fn set_custom_vault_dir(
    app: AppHandle,
    state: State<'_, AppState>,
    path: String,
) -> Result<RuntimeInfo, String> {
    let trimmed = path.trim();
    if trimmed.is_empty() {
        return Err("缓存目录路径不能为空".into());
    }
    let next_root = PathBuf::from(trimmed);
    let new_storage = {
        let current = state.storage.lock().unwrap();
        current.migrate_to(next_root)?
    };
    crate::save_custom_vault_dir_config(&app, Some(trimmed))?;

    let info = RuntimeInfo {
        is_tauri: true,
        platform: format!("Tauri 2.0 ({} / {})", std::env::consts::OS, std::env::consts::ARCH),
        vault_dir: new_storage.root_dir.to_string_lossy().to_string(),
        backup_dir: new_storage.backups_dir.to_string_lossy().to_string(),
    };
    *state.storage.lock().unwrap() = new_storage;
    Ok(info)
}

#[tauri::command]
pub async fn pick_vault_directory(app: AppHandle) -> Result<Option<String>, String> {
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        use tauri_plugin_dialog::DialogExt;
        let picked = tauri::async_runtime::spawn_blocking(move || {
            app.dialog()
                .file()
                .set_title("选择 ArcVault 缓存与备份目录")
                .blocking_pick_folder()
        })
        .await
        .map_err(|e| e.to_string())?;
        Ok(picked.map(|p| p.to_string()))
    }
    #[cfg(any(target_os = "android", target_os = "ios"))]
    {
        let _ = app;
        Ok(None)
    }
}

#[tauri::command]
pub async fn pick_local_model_file(app: AppHandle) -> Result<Option<String>, String> {
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        use tauri_plugin_dialog::DialogExt;
        let picked = tauri::async_runtime::spawn_blocking(move || {
            app.dialog()
                .file()
                .set_title("选择本地模型文件")
                .add_filter(
                    "Model Files",
                    &["gguf", "onnx", "safetensors", "bin", "pt", "pth", "mlmodel", "tflite"],
                )
                .blocking_pick_file()
        })
        .await
        .map_err(|e| e.to_string())?;
        Ok(picked.map(|p| p.to_string()))
    }
    #[cfg(any(target_os = "android", target_os = "ios"))]
    {
        let _ = app;
        Ok(None)
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DocConvertResult {
    pub ok: bool,
    pub converter: Option<String>,
    pub docx_bytes: Option<Vec<u8>>,
    pub message: String,
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
struct TempDirGuard(PathBuf);

#[cfg(not(any(target_os = "android", target_os = "ios")))]
impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
fn wait_child_with_timeout(
    mut child: std::process::Child,
    timeout: std::time::Duration,
) -> Result<std::process::ExitStatus, String> {
    let deadline = std::time::Instant::now() + timeout;
    loop {
        match child.try_wait() {
            Ok(Some(status)) => return Ok(status),
            Ok(None) => {
                if std::time::Instant::now() >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err("转换进程超时".into());
                }
                std::thread::sleep(std::time::Duration::from_millis(120));
            }
            Err(e) => return Err(e.to_string()),
        }
    }
}

#[cfg(target_os = "windows")]
fn try_windows_com_convert(
    prog_id: &str,
    in_path: &std::path::Path,
    out_path: &std::path::Path,
) -> Result<Vec<u8>, String> {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x08000000;

    let script = r#"
$ErrorActionPreference = 'Stop'
$inPath = $env:ARCVAULT_DOC_IN
$outPath = $env:ARCVAULT_DOC_OUT
$progId = $env:ARCVAULT_COM_PROGID
$app = $null
$doc = $null
try {
  $app = New-Object -ComObject $progId
  try { $app.Visible = $false } catch {}
  try { $app.DisplayAlerts = 0 } catch {}
  $doc = $app.Documents.Open($inPath, $false, $true)
  try {
    $doc.SaveAs2($outPath, 16)
  } catch {
    $doc.SaveAs($outPath, 16)
  }
} finally {
  if ($doc -ne $null) {
    try { $doc.Close($false) } catch {}
    try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($doc) } catch {}
  }
  if ($app -ne $null) {
    try { $app.Quit() } catch {}
    try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($app) } catch {}
  }
}
"#;

    let child = std::process::Command::new("powershell.exe")
        .args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", script])
        .env("ARCVAULT_DOC_IN", in_path)
        .env("ARCVAULT_DOC_OUT", out_path)
        .env("ARCVAULT_COM_PROGID", prog_id)
        .creation_flags(CREATE_NO_WINDOW)
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::piped())
        .spawn()
        .map_err(|e| e.to_string())?;

    let status = wait_child_with_timeout(child, std::time::Duration::from_secs(25))?;
    if !status.success() {
        return Err(format!("{prog_id} exited with status {status}"));
    }
    let out_bytes = fs::read(out_path).map_err(|e| e.to_string())?;
    if out_bytes.len() < 4 || &out_bytes[..4] != b"PK\x03\x04" {
        return Err(format!("{prog_id} did not produce a valid .docx archive"));
    }
    Ok(out_bytes)
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
fn try_libreoffice_convert(
    in_path: &std::path::Path,
    out_dir: &std::path::Path,
    expected_out: &std::path::Path,
) -> Result<Vec<u8>, String> {
    let mut candidates: Vec<PathBuf> = vec![PathBuf::from("soffice"), PathBuf::from("libreoffice")];
    #[cfg(target_os = "windows")]
    {
        candidates.push(PathBuf::from(r"C:\Program Files\LibreOffice\program\soffice.exe"));
        candidates.push(PathBuf::from(r"C:\Program Files (x86)\LibreOffice\program\soffice.exe"));
    }
    #[cfg(target_os = "macos")]
    {
        candidates.push(PathBuf::from("/Applications/LibreOffice.app/Contents/MacOS/soffice"));
    }

    for bin in candidates {
        let mut cmd = std::process::Command::new(&bin);
        cmd.args(["--headless", "--norestore", "--convert-to", "docx", "--outdir"])
            .arg(out_dir)
            .arg(in_path)
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null());

        #[cfg(target_os = "windows")]
        {
            use std::os::windows::process::CommandExt;
            cmd.creation_flags(0x08000000);
        }

        if let Ok(child) = cmd.spawn() {
            if let Ok(status) = wait_child_with_timeout(child, std::time::Duration::from_secs(30)) {
                if status.success() && expected_out.exists() {
                    let bytes = fs::read(expected_out).map_err(|e| e.to_string())?;
                    if bytes.len() >= 4 && &bytes[..4] == b"PK\x03\x04" {
                        return Ok(bytes);
                    }
                }
            }
        }
    }
    Err("未检测到可用 LibreOffice".into())
}

#[tauri::command]
pub async fn convert_doc_to_docx(
    bytes: Vec<u8>,
    filename: String,
) -> Result<DocConvertResult, String> {
    #[cfg(any(target_os = "android", target_os = "ios"))]
    {
        let _ = (bytes, filename);
        return Ok(DocConvertResult {
            ok: false,
            converter: None,
            docx_bytes: None,
            message: "移动端暂不支持自动无损转换旧版 .doc，请先在 WPS 或 Microsoft Word 中将文件「另存为 .docx」后再导入。".into(),
        });
    }

    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        if bytes.len() >= 4 && &bytes[..4] == b"PK\x03\x04" {
            return Ok(DocConvertResult {
                ok: true,
                converter: Some("passthrough".into()),
                docx_bytes: Some(bytes),
                message: "文件已是 .docx 格式".into(),
            });
        }

        let res = tauri::async_runtime::spawn_blocking(move || -> DocConvertResult {
            let work_dir = std::env::temp_dir().join(format!(
                "arcvault_doc_{}_{}",
                std::process::id(),
                uuid::Uuid::new_v4()
            ));
            if let Err(e) = fs::create_dir_all(&work_dir) {
                return DocConvertResult {
                    ok: false,
                    converter: None,
                    docx_bytes: None,
                    message: format!("创建临时转换目录失败：{e}"),
                };
            }
            let _guard = TempDirGuard(work_dir.clone());

            let safe_stem = std::path::Path::new(&filename)
                .file_stem()
                .and_then(|s| s.to_str())
                .map(|s| s.chars().map(|c| if c.is_alphanumeric() || c == '_' || c == '-' { c } else { '_' }).collect::<String>())
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| "legacy_doc".into());

            let in_path = work_dir.join(format!("{safe_stem}.doc"));
            let out_path = work_dir.join(format!("{safe_stem}.docx"));
            if let Err(e) = fs::write(&in_path, &bytes) {
                return DocConvertResult {
                    ok: false,
                    converter: None,
                    docx_bytes: None,
                    message: format!("写入临时 .doc 文件失败：{e}"),
                };
            }

            #[cfg(target_os = "windows")]
            {
                for (prog_id, label) in [
                    ("Word.Application", "Microsoft Word"),
                    ("KWPS.Application", "WPS Office"),
                    ("WPS.Application", "WPS Office"),
                ] {
                    if let Ok(converted) = try_windows_com_convert(prog_id, &in_path, &out_path) {
                        return DocConvertResult {
                            ok: true,
                            converter: Some(label.into()),
                            docx_bytes: Some(converted),
                            message: format!("已调用本机 {label} 无损转为 .docx"),
                        };
                    }
                    let _ = fs::remove_file(&out_path);
                }
            }

            if let Ok(converted) = try_libreoffice_convert(&in_path, &work_dir, &out_path) {
                return DocConvertResult {
                    ok: true,
                    converter: Some("LibreOffice".into()),
                    docx_bytes: Some(converted),
                    message: "已调用本机 LibreOffice 无损转为 .docx".into(),
                };
            }

            DocConvertResult {
                ok: false,
                converter: None,
                docx_bytes: None,
                message: "未检测到本机 Microsoft Word、WPS Office 或 LibreOffice，请先在 Word/WPS 中将 .doc「另存为 .docx」后再导入。".into(),
            }
        })
        .await
        .map_err(|e| e.to_string())?;

        Ok(res)
    }
}

#[tauri::command]
pub async fn pick_local_model_directory(app: AppHandle) -> Result<Option<String>, String> {
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        use tauri_plugin_dialog::DialogExt;
        let picked = tauri::async_runtime::spawn_blocking(move || {
            app.dialog()
                .file()
                .set_title("选择本地模型目录")
                .blocking_pick_folder()
        })
        .await
        .map_err(|e| e.to_string())?;
        Ok(picked.map(|p| p.to_string()))
    }
    #[cfg(any(target_os = "android", target_os = "ios"))]
    {
        let _ = app;
        Ok(None)
    }
}
