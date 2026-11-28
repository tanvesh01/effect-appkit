/** Exact native AppKit criteria, ANDed together. Role is a raw AX role (e.g. AXButton);
 * id matches an accessibility identifier or the NSView identifier used by data-testid. */
export type NativeLocator =
  | { readonly role: string; readonly label?: string; readonly id?: string }
  | { readonly role?: string; readonly label: string; readonly id?: string }
  | { readonly role?: string; readonly label?: string; readonly id: string }

export type NativeStep =
  | { readonly action: "expect" | "expectFocused" | "press" | "focus"; readonly target: NativeLocator }
  | { readonly action: "insertText"; readonly target: NativeLocator; readonly text: string }

/** Serialize a fixture for Swift's in-process NativeTestDriver.runFixture(_:timeout:).
 * `expect` and `expectFocused` wait for AppKit; actions run immediately. This does not
 * execute a Play story, send model messages, or connect to a running application. */
export const nativeFixture = (steps: readonly NativeStep[]): string => JSON.stringify(steps)
