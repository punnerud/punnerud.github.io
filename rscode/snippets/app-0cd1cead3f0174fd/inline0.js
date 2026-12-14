
        export function language() { return navigator.language || 'en-US'; }
        export function store(locale) {
            try {
                if (locale === undefined) { localStorage.removeItem('rscode.locale'); } else { localStorage.setItem('rscode.locale', locale); }
            } catch {}
        }
        export function reload() { location.reload(); }
    