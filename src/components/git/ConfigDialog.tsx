import { useCallback, useEffect, useState } from "react";
import { useRepoStore } from "../../store/repoStore";
import { useUIStore } from "../../store/uiStore";
import { git, type ConfigEntry, type ConfigScope } from "../../ipc/git";

const labelStyle = { color: "var(--text-faint)" };

export function ConfigDialog() {
  const { activeRepoPath } = useRepoStore();
  const { isConfigDialogOpen, closeConfigDialog } = useUIStore();
  const [scope, setScope] = useState<ConfigScope>("local");
  const [entries, setEntries] = useState<ConfigEntry[]>([]);
  const [edits, setEdits] = useState<Record<string, string>>({});
  const [newKey, setNewKey] = useState("");
  const [newValue, setNewValue] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    if (!activeRepoPath) return;
    try {
      setEntries(await git.listConfig(activeRepoPath, scope));
      setEdits({});
      setError(null);
    } catch (e) {
      setEntries([]);
      setError(String(e));
    }
  }, [activeRepoPath, scope]);

  useEffect(() => {
    if (isConfigDialogOpen) void load();
  }, [isConfigDialogOpen, load]);

  if (!isConfigDialogOpen || !activeRepoPath) return null;

  const run = async (op: () => Promise<void>) => {
    setBusy(true);
    try {
      await op();
      await load();
    } catch (e) {
      setError(String(e));
    } finally {
      setBusy(false);
    }
  };

  const save = (key: string, value: string) =>
    run(() => git.setConfig(activeRepoPath, scope, key, value));
  const remove = (key: string) => run(() => git.unsetConfig(activeRepoPath, scope, key));
  const add = () =>
    run(async () => {
      await git.setConfig(activeRepoPath, scope, newKey, newValue);
      setNewKey("");
      setNewValue("");
    });

  return (
    <div className="fixed inset-0 bg-black/50 backdrop-blur-sm flex items-center justify-center z-50">
      <div className="glass-panel w-[640px] max-w-[calc(100vw-32px)] max-h-[85vh] p-6 flex flex-col overflow-y-auto">
        <div className="relative z-10 flex flex-col min-h-0 min-w-0">
          <h2 className="text-[15px] font-semibold mb-1" style={{ color: "var(--text-primary)" }}>
            Git config
          </h2>
          <p className="text-[12px] mb-3" style={{ color: "var(--text-muted)" }}>
            {scope === "local"
              ? "Settings for this repository (.git/config)."
              : "Settings for your user account (~/.gitconfig)."}
          </p>

          <div className="flex gap-2 mb-3">
            {(["local", "global"] as const).map((s) => (
              <button
                key={s}
                type="button"
                onClick={() => setScope(s)}
                className={`glass-btn px-4 py-1.5 rounded-lg ${scope === s ? "glass-btn-accent" : ""}`}
              >
                {s === "local" ? "Repository" : "Global"}
              </button>
            ))}
          </div>

          {error && (
            <p className="text-[12px] mb-2" style={{ color: "var(--danger, #e5484d)" }}>
              {error}
            </p>
          )}

          <div className="overflow-y-auto min-h-0 mb-3 pr-1" style={{ maxHeight: "44vh" }}>
            {entries.length === 0 && !error && (
              <p className="text-[12px]" style={{ color: "var(--text-muted)" }}>
                No entries in this scope.
              </p>
            )}
            {entries.map((e) => {
              const value = edits[e.key] ?? e.value;
              const dirty = value !== e.value;
              return (
                <div key={e.key} className="flex items-center gap-2 mb-1.5">
                  <span
                    className="w-[30%] max-w-[200px] shrink-0 truncate text-[12px] font-mono"
                    title={e.key}
                    style={{ color: "var(--text-secondary)" }}
                  >
                    {e.key}
                  </span>
                  <input
                    className="glass-input flex-1 min-w-0 text-[12px]"
                    value={value}
                    onChange={(ev) => setEdits((m) => ({ ...m, [e.key]: ev.target.value }))}
                    onKeyDown={(ev) => ev.key === "Enter" && dirty && !busy && void save(e.key, value)}
                  />
                  <button
                    type="button"
                    disabled={!dirty || busy}
                    onClick={() => void save(e.key, value)}
                    className="glass-btn glass-btn-accent px-3 py-1 rounded-lg"
                  >
                    Save
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void remove(e.key)}
                    className="glass-btn px-3 py-1 rounded-lg"
                    title="Remove this setting"
                  >
                    ✕
                  </button>
                </div>
              );
            })}
          </div>

          <span className="text-[10px] font-semibold uppercase tracking-wider mb-1" style={labelStyle}>
            Add setting
          </span>
          <div className="flex items-center gap-2 mb-5">
            <input
              className="glass-input w-[30%] max-w-[200px] shrink-0 min-w-0 text-[12px] font-mono"
              placeholder="user.email"
              value={newKey}
              onChange={(e) => setNewKey(e.target.value)}
            />
            <input
              className="glass-input flex-1 min-w-0 text-[12px]"
              placeholder="value"
              value={newValue}
              onChange={(e) => setNewValue(e.target.value)}
              onKeyDown={(e) => e.key === "Enter" && newKey.trim() && !busy && void add()}
            />
            <button
              type="button"
              disabled={!newKey.trim() || busy}
              onClick={() => void add()}
              className="glass-btn glass-btn-accent px-3 py-1 rounded-lg"
            >
              Add
            </button>
          </div>

          <div className="flex justify-end">
            <button type="button" onClick={closeConfigDialog} className="glass-btn px-5 py-2 rounded-lg">
              Close
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
