<!-- The opening instruction is adapted from Open Code Review v1.12.9 rule_docs/python.md, Apache-2.0. -->
> Favor precision over recall. Raise an issue only when you are confident it is a real defect, and stay silent when the surrounding context is unclear. A false alarm costs more reviewer trust than a missed minor issue. Treat security and correctness findings as blocking, and style or idiom suggestions as non-blocking.

These rules cover Vue 3 single-file components. Apply them to the template, script, and style blocks.

#### Reactivity
- **Destructuring.** Destructuring a `reactive()` object or a Pinia store loses reactivity. Use `toRefs()`, or `storeToRefs()` for Pinia.
- **Props destructuring.** Props destructured from `defineProps()` stay reactive only from Vue 3.5. Passing a destructured prop to `watch()` or a composable still needs a getter, such as `() => count`.
- **Replacing state.** Assigning a new object to a variable that holds `reactive()` state disconnects it. Use `ref()` for values that get replaced.
- **refs in script.** Read and write a `ref` through `.value` in script. Templates unwrap top-level refs, so `.value` doesn't belong there.
- **Derived state.** Use `computed()` for values derived from other state. A computed getter has no side effects and no async work, and code never assigns to a read-only computed.
- **Watchers.** Use `watch()` and `watchEffect()` for side effects only. A watcher that starts async work cancels or ignores stale results with its `onCleanup` argument or `onWatcherCleanup()`. Flag `deep: true` on large objects when watching one property would do.

#### Props, events, and v-model
- **Prop mutation.** Never assign to a prop or mutate an object passed as a prop. Emit an event, or use `defineModel()` for two-way binding.
- **Declarations.** Declare props with `defineProps()` and events with `defineEmits()`. In TypeScript components, give both types.
- **provide and inject.** In TypeScript, type injection keys with `InjectionKey`. A component that injects a value handles it being missing.

#### Templates
- **v-for keys.** Every `v-for` has a `:key`. Use a stable ID from the data, not the index, when the list can reorder or items hold state.
- **v-if with v-for.** Don't put `v-if` and `v-for` on the same element. In Vue 3, `v-if` runs first and can't see the loop variable. Filter in a computed, or move `v-if` to a wrapping `<template>`.
- **Template logic.** Keep template expressions short. Move anything longer than a simple condition or call into a computed or a method.
- **v-html.** Never pass user-supplied content to `v-html`. If HTML must render, sanitize it first and say where.
- **DOM access.** Use template refs instead of `document.querySelector` and manual DOM changes.

#### Lifecycle and cleanup
- Listeners, timers, observers, and subscriptions added in `onMounted()` are removed in `onUnmounted()`.

#### Components and styles
- **Names.** Component names have more than one word, such as `TodoItem`, not `Item`. Root `App` components are the exception.
- **Style scope.** Styles in components other than the root use `scoped` or CSS modules. Flag unscoped selectors that could leak into other components.

#### Script checks
- **Dead code.** Flag code that can never run, variables that are never read, and large blocks of commented-out code.
- **Declarations and equality.** Use `let` or `const`, never `var`. Use `===` and `!==`, never `==` and `!=`.
- **TypeScript types.** Avoid `any`. Where it's needed, a comment says why.
- **Async code.** Async work handles its errors, and the component shows loading and error states for data it fetches. Run independent requests together with `Promise.all`.
- **Code injection.** Never use `eval()`, the `Function()` constructor, or the string forms of `setTimeout` and `setInterval`.
- **Secrets.** Flag API keys, tokens, and other sensitive data in component code.
