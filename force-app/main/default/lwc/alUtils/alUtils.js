/** Shared helpers for the AutomationLens components. */

/** Turns an Apex, wire or JS error (or a list of them) into one readable string. */
export function reduceErrors(errors) {
    const list = Array.isArray(errors) ? errors : [errors];
    return list
        .filter((e) => !!e)
        .map((e) => {
            if (Array.isArray(e.body)) {
                return e.body.map((b) => b.message).join(', ');
            }
            if (e.body && typeof e.body.message === 'string') {
                return e.body.message;
            }
            if (typeof e.message === 'string') {
                return e.message;
            }
            return e.statusText || String(e);
        })
        .join('; ');
}

export const EVENTS = ['Insert', 'Update', 'Delete', 'Undelete'];

export const SEVERITY_ICONS = {
    Critical: 'utility:error',
    Warning: 'utility:warning',
    Info: 'utility:info'
};

export const SEVERITY_VARIANTS = {
    Critical: 'error',
    Warning: 'warning',
    Info: ''
};

/** Lowercase label for automation types used in badges and filters. */
export const AUTOMATION_TYPES = [
    'Flow',
    'Apex Trigger',
    'Validation Rule',
    'Workflow Rule',
    'Process Builder',
    'Duplicate Rule',
    'Assignment Rule',
    'Roll-up Summary'
];

export function isRunning(status) {
    return ['Queued', 'Collecting', 'Parsing', 'Analyzing'].includes(status);
}

/** Triggers a browser download of text content. */
export function downloadText(fileName, text, mimeType = 'text/markdown') {
    const link = document.createElement('a');
    link.href = `data:${mimeType};charset=utf-8,` + encodeURIComponent(text);
    link.download = fileName;
    link.style.display = 'none';
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
}
