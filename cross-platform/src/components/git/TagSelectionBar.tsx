interface Props {
  selected: number;
  total: number;
  disabled?: boolean;
  onSelectAll: () => void;
  onUnselectAll: () => void;
}

export function TagSelectionBar({ selected, total, disabled, onSelectAll, onUnselectAll }: Props) {
  return (
    <div
      className="flex items-center gap-2 shrink-0 text-[11px]"
      style={{ color: "var(--text-muted)" }}
    >
      <button
        type="button"
        disabled={disabled || selected === total}
        className="glass-btn px-2.5 py-1 rounded-md"
        onClick={onSelectAll}
      >
        Select all
      </button>
      <button
        type="button"
        disabled={disabled || selected === 0}
        className="glass-btn px-2.5 py-1 rounded-md"
        onClick={onUnselectAll}
      >
        Unselect all
      </button>
      <span className="ml-auto">
        {selected}/{total} selected
      </span>
    </div>
  );
}
