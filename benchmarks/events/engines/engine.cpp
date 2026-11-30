#include "engine.h"
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <stdexcept>
#include <optional>
#include <string>
#include <time.h>

#ifdef HERMES
#include <hermes/hermes.h>
namespace jsi = facebook::jsi;
#else
#include <JavaScriptCore/JavaScriptCore.h>
#endif

static uint64_t entry, committed;
static int entries, commits, updates, model;

[[noreturn]] static void fail(const char *message) {
    std::fprintf(stderr, "Engine benchmark: %s\n", message);
    std::exit(1);
}

static uint64_t now() { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
static void mark() { entry = now(); ++entries; }
static void commit(int count, int value) {
    committed = now(); ++commits; updates = count; model = value;
}

#ifdef HERMES
static std::unique_ptr<facebook::hermes::HermesRuntime> runtime;
static std::optional<jsi::Function> listener;

static void bind(const char *name, unsigned args, jsi::HostFunctionType host) {
    auto id = jsi::PropNameID::forAscii(*runtime, name);
    runtime->global().setProperty(*runtime, id, jsi::Function::createFromHostFunction(*runtime, id, args, std::move(host)));
}
static void evaluate(std::string source, const char *name) {
    runtime->evaluateJavaScript(std::make_shared<jsi::StringBuffer>(std::move(source)), name);
    runtime->drainMicrotasks();
}
static void open() {
    runtime = facebook::hermes::makeHermesRuntime(hermes::vm::RuntimeConfig::Builder().withMicrotaskQueue(true).build());
    bind("benchListen", 1, [](jsi::Runtime &rt, const jsi::Value &, const jsi::Value *a, size_t) {
        if (a[0].isNull()) listener.reset();
        else listener = a[0].asObject(rt).asFunction(rt);
        return jsi::Value::undefined();
    });
    bind("markEntry", 0, [](jsi::Runtime &, const jsi::Value &, const jsi::Value *, size_t) {
        mark();
        return jsi::Value::undefined();
    });
    bind("benchCommit", 2, [](jsi::Runtime &, const jsi::Value &, const jsi::Value *a, size_t) {
        commit(a[0].asNumber(), a[1].asNumber());
        return jsi::Value::undefined();
    });
}
static void emit(const uint8_t *json, size_t length) {
    if (!listener) fail("Missing Hermes listener");
    listener->call(*runtime, jsi::String::createFromUtf8(*runtime, json, length));
    runtime->drainMicrotasks();
}
#else
static JSGlobalContextRef context;
static JSObjectRef listener;

class String {
public:
    explicit String(const char *chars) : ref(JSStringCreateWithUTF8CString(chars)) {}
    ~String() { JSStringRelease(ref); }
    const JSStringRef ref;
};
static void check(JSValueRef error) {
    if (!error) return;
    auto str = JSValueToStringCopy(context, error, nullptr);
    std::string message(JSStringGetMaximumUTF8CStringSize(str), '\0');
    JSStringGetUTF8CString(str, message.data(), message.size());
    JSStringRelease(str);
    fail(message.c_str());
}
static void bind(const char *name, JSObjectCallAsFunctionCallback host) {
    String key(name);
    JSObjectSetProperty(context, JSContextGetGlobalObject(context), key.ref,
                        JSObjectMakeFunctionWithCallback(context, key.ref, host), 0, nullptr);
}
static void evaluate(const std::string &source, const char *name) {
    JSValueRef error = nullptr;
    JSEvaluateScript(context, String(source.c_str()).ref, nullptr, String(name).ref, 1, &error);
    check(error);
}
static void open() {
    context = JSGlobalContextCreate(nullptr);
    bind("benchListen", [](JSContextRef ctx, JSObjectRef, JSObjectRef, size_t, const JSValueRef a[], JSValueRef *) {
        auto next = JSValueIsNull(ctx, a[0]) ? nullptr : JSValueToObject(ctx, a[0], nullptr);
        if (next) JSValueProtect(ctx, next);
        if (listener) JSValueUnprotect(ctx, listener);
        listener = next;
        return JSValueMakeUndefined(ctx);
    });
    bind("markEntry", [](JSContextRef ctx, JSObjectRef, JSObjectRef, size_t, const JSValueRef[], JSValueRef *) {
        mark();
        return JSValueMakeUndefined(ctx);
    });
    bind("benchCommit", [](JSContextRef ctx, JSObjectRef, JSObjectRef, size_t, const JSValueRef a[], JSValueRef *) {
        commit(JSValueToNumber(ctx, a[0], nullptr), JSValueToNumber(ctx, a[1], nullptr));
        return JSValueMakeUndefined(ctx);
    });
}
static void emit(const uint8_t *json, size_t) {
    if (!listener) fail("Missing JavaScriptCore listener");
    auto payload = JSValueMakeString(context, String(reinterpret_cast<const char *>(json)).ref);
    JSValueRef error = nullptr;
    JSObjectCallAsFunction(context, listener, nullptr, 1, &payload, &error);
    check(error);
}
#endif

void bench_open(const char *path, const char *configuration, int initialModel) {
    try {
        std::ifstream input(path, std::ios::binary);
        if (!input) fail(path);
        std::string bundle((std::istreambuf_iterator<char>(input)), {});
        open();
        evaluate(configuration, "configuration.js");
        evaluate(std::move(bundle), path);
        if (updates != 0 || model != initialModel || commits != 1 || !listener) fail("Effect did not mount at the expected model");
    } catch (const std::exception &error) { fail(error.what()); }
}

BenchSample bench_emit(const uint8_t *json, size_t length, int expectedUpdates, int expectedModel) {
    int previousEntries = entries, previousCommits = commits, expectedCommits = expectedUpdates - updates;
    auto start = now();
    try { emit(json, length); }
    catch (const std::exception &error) { fail(error.what()); }
    if (entries != previousEntries + 1 || commits != previousCommits + expectedCommits ||
        updates != expectedUpdates || model != expectedModel || entry < start || committed < entry) {
        std::fprintf(stderr, "Expected update %d, model %d; got %d, %d; handler +%d, commit +%d\n",
                     expectedUpdates, expectedModel, updates, model, entries - previousEntries, commits - previousCommits);
        fail("Incorrect Effect delivery");
    }
    return {entry - start, committed - start};
}

void bench_close() {
    evaluate("__suUnmount()", "unmount.js");
#ifdef HERMES
    listener.reset();
    runtime.reset();
#else
    if (listener) JSValueUnprotect(context, listener);
    JSGlobalContextRelease(context);
#endif
}
