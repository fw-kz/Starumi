// Runs the scripts of modules on Windows.
//
// On an iPhone they run in JavaScriptCore, which comes with iOS. Windows has
// nothing like it, so this offers the same functions, by the same names, made
// from QuickJS. `lib/services/modules/javascript.dart` can't tell them apart.
// Only what that file uses is here.
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "quickjs.h"

#ifdef _WIN32
#include <windows.h>
#define OFFER __declspec(dllexport)
static double now(void) { return (double)GetTickCount64() / 1000; }
#else
#include <time.h>
#define OFFER __attribute__((visibility("default")))
static double now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}
#endif

typedef struct Text {
  size_t length;
  uint16_t *letters;
} Text;

struct Place;

// What Dart holds in its hand for a value.
typedef struct Handle {
  JSValue value;
  int protections;
  struct Handle *next, *previous;
} Handle;

typedef bool (*OnLimit)(struct Place *place, void *data);
typedef Handle *(*OnCall)(struct Place *place, Handle *function, Handle *self,
                          size_t count, Handle *const *arguments,
                          Handle **problem);

typedef struct Group {
  JSRuntime *runtime;
  double limit;
  double end;
  OnLimit on_limit;
  void *data;
  struct Place *place;
} Group;

typedef struct Place {
  Group *group;
  JSContext *context;
  // A list of all handles that aren't freed yet.
  Handle all;
  int depth;
} Place;

static Handle *handle_of(Place *place, JSValue value) {
  Handle *handle = calloc(1, sizeof(Handle));
  handle->value = value;
  handle->next = place->all.next;
  handle->previous = &place->all;
  if (handle->next) handle->next->previous = handle;
  place->all.next = handle;
  return handle;
}

static void free_handle(Place *place, Handle *handle) {
  handle->previous->next = handle->next;
  if (handle->next) handle->next->previous = handle->previous;
  JS_FreeValue(place->context, handle->value);
  free(handle);
}

static int on_interrupt(JSRuntime *runtime, void *data) {
  Group *group = data;
  if (group->limit <= 0 || !group->place || now() < group->end) return 0;
  return !group->on_limit || group->on_limit(group->place, group->data);
}

// Isolates move from thread to thread, and a script gets its whole time anew
// each time it is called.
static void enter(Place *place) {
  if (place->depth++ > 0) return;
  JS_UpdateStackTop(place->group->runtime);
  place->group->place = place;
  place->group->end = now() + place->group->limit;
}

// JavaScriptCore does what had to wait before it gives control back, and
// forgets what nobody protects.
static void leave(Place *place, Handle *result, Handle *problem) {
  if (place->depth == 1) {
    JSContext *context;
    int done;
    while ((done = JS_ExecutePendingJob(place->group->runtime, &context)) > 0) {
    }
    if (done < 0) JS_FreeValue(context, JS_GetException(context));
    Handle *next;
    for (Handle *each = place->all.next; each; each = next) {
      next = each->next;
      if (each->protections == 0 && each != result && each != problem) {
        free_handle(place, each);
      }
    }
  }
  place->depth--;
}

static Handle *finish(Place *place, JSValue value, Handle **problem) {
  Handle *result = NULL, *wrong = NULL;
  if (JS_IsException(value)) {
    wrong = handle_of(place, JS_GetException(place->context));
    if (problem) *problem = wrong;
  } else {
    result = handle_of(place, value);
  }
  leave(place, result, wrong);
  return result;
}

OFFER Group *JSContextGroupCreate(void) {
  Group *group = calloc(1, sizeof(Group));
  group->runtime = JS_NewRuntime();
  JS_SetInterruptHandler(group->runtime, on_interrupt, group);
  // Dart gives its threads less room than a program usually has.
  JS_SetMaxStackSize(group->runtime, 512 * 1024);
  return group;
}

OFFER void JSContextGroupRelease(Group *group) {
  JS_FreeRuntime(group->runtime);
  free(group);
}

OFFER void JSContextGroupSetExecutionTimeLimit(Group *group, double seconds,
                                               OnLimit on_limit, void *data) {
  group->limit = seconds;
  group->on_limit = on_limit;
  group->data = data;
}

// JavaScriptCore says in which line a mistake is. QuickJS only does so in the
// text of the stack.
static const char with_lines[] =
    "Object.defineProperty(Error.prototype, 'line', { configurable: true,"
    "get() {"
    "  const found = /:(\\d+)(?::\\d+)?\\)?$/m.exec(this.stack ?? '');"
    "  return found ? Number(found[1]) : undefined;"
    "},"
    "set(value) {"
    "  Object.defineProperty(this, 'line',"
    "      { value, writable: true, configurable: true });"
    "}});";

OFFER Place *JSGlobalContextCreateInGroup(Group *group, void *kind) {
  Place *place = calloc(1, sizeof(Place));
  place->group = group;
  JS_UpdateStackTop(group->runtime);
  place->context = JS_NewContext(group->runtime);
  JS_SetContextOpaque(place->context, place);
  JS_FreeValue(place->context,
               JS_Eval(place->context, with_lines, sizeof(with_lines) - 1,
                       "app", JS_EVAL_TYPE_GLOBAL));
  return place;
}

OFFER void JSGlobalContextRelease(Place *place) {
  JS_UpdateStackTop(place->group->runtime);
  while (place->all.next) free_handle(place, place->all.next);
  if (place->group->place == place) place->group->place = NULL;
  JS_FreeContext(place->context);
  free(place);
}

OFFER Text *JSStringCreateWithCharacters(const uint16_t *letters,
                                         size_t length) {
  Text *text = calloc(1, sizeof(Text));
  text->length = length;
  text->letters = malloc((length + 1) * sizeof(uint16_t));
  memcpy(text->letters, letters, length * sizeof(uint16_t));
  text->letters[length] = 0;
  return text;
}

OFFER void JSStringRelease(Text *text) {
  free(text->letters);
  free(text);
}

OFFER size_t JSStringGetLength(const Text *text) { return text->length; }

OFFER const uint16_t *JSStringGetCharactersPtr(const Text *text) {
  return text->letters;
}

OFFER Handle *JSValueMakeString(Place *place, const Text *text) {
  return handle_of(
      place, JS_NewStringUTF16(place->context, text->letters, text->length));
}

OFFER Text *JSValueToStringCopy(Place *place, const Handle *handle,
                                Handle **problem) {
  size_t length;
  const uint16_t *letters = JS_ToCStringLenUTF16(
      place->context, &length, handle ? handle->value : JS_UNDEFINED);
  if (!letters) {
    JS_FreeValue(place->context, JS_GetException(place->context));
    return NULL;
  }
  Text *text = JSStringCreateWithCharacters(letters, length);
  JS_FreeCStringUTF16(place->context, letters);
  return text;
}

OFFER bool JSValueIsObject(Place *place, const Handle *handle) {
  return JS_IsObject(handle->value);
}

OFFER void JSValueProtect(Place *place, Handle *handle) {
  handle->protections++;
}

OFFER void JSValueUnprotect(Place *place, Handle *handle) {
  if (--handle->protections == 0 && place->depth == 0) {
    free_handle(place, handle);
  }
}

OFFER Handle *JSObjectGetProperty(Place *place, const Handle *object,
                                  const Text *name, Handle **problem) {
  JSContext *context = place->context;
  JSValue key = JS_NewStringUTF16(context, name->letters, name->length);
  JSAtom atom = JS_ValueToAtom(context, key);
  JSValue value = JS_GetProperty(context, object->value, atom);
  JS_FreeAtom(context, atom);
  JS_FreeValue(context, key);
  if (JS_IsException(value)) {
    value = JS_GetException(context);
    if (problem) {
      *problem = handle_of(place, value);
    } else {
      JS_FreeValue(context, value);
    }
    return NULL;
  }
  return handle_of(place, value);
}

OFFER Handle *JSEvaluateScript(Place *place, const Text *code, Handle *self,
                               const Text *name, int line, Handle **problem) {
  JSContext *context = place->context;
  enter(place);
  JSValue text = JS_NewStringUTF16(context, code->letters, code->length);
  size_t length;
  const char *utf8 = JS_ToCStringLen(context, &length, text);
  JSValue value =
      utf8 ? JS_Eval(context, utf8, length, "script", JS_EVAL_TYPE_GLOBAL)
           : JS_EXCEPTION;
  if (utf8) JS_FreeCString(context, utf8);
  JS_FreeValue(context, text);
  return finish(place, value, problem);
}

OFFER Handle *JSObjectCallAsFunction(Place *place, Handle *function,
                                     Handle *self, size_t count,
                                     Handle *const *arguments,
                                     Handle **problem) {
  enter(place);
  JSValueConst *values = malloc((count + 1) * sizeof(JSValueConst));
  for (size_t i = 0; i < count; i++) values[i] = arguments[i]->value;
  JSValue value =
      JS_Call(place->context, function->value,
              self ? self->value : JS_UNDEFINED, (int)count, values);
  free(values);
  return finish(place, value, problem);
}

static JSValue on_call(JSContext *context, JSValueConst self, int count,
                       JSValueConst *arguments, int magic,
                       JSValueConst *data) {
  Place *place = JS_GetContextOpaque(context);
  int64_t address;
  JS_ToBigInt64(context, &address, data[0]);
  OnCall callback = (OnCall)(intptr_t)address;
  Handle **handles = malloc((count + 1) * sizeof(Handle *));
  for (int i = 0; i < count; i++) {
    handles[i] = handle_of(place, JS_DupValue(context, arguments[i]));
  }
  Handle *problem = NULL;
  Handle *answer =
      callback(place, NULL, NULL, (size_t)count, handles, &problem);
  JSValue value =
      answer ? JS_DupValue(context, answer->value) : JS_UNDEFINED;
  if (answer && answer->protections == 0) free_handle(place, answer);
  for (int i = 0; i < count; i++) free_handle(place, handles[i]);
  free(handles);
  return value;
}

OFFER Handle *JSObjectMakeFunctionWithCallback(Place *place, const Text *name,
                                               OnCall callback) {
  JSContext *context = place->context;
  JSValue address = JS_NewBigInt64(context, (int64_t)(intptr_t)callback);
  JSValue function = JS_NewCFunctionData(context, on_call, 0, 0, 1, &address);
  JS_FreeValue(context, address);
  return handle_of(place, function);
}
