#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct shaderc_compile_options* shaderc_compile_options_t;

__attribute__((visibility("default")))
void shaderc_compile_options_set_preserve_bindings(
    shaderc_compile_options_t options, bool preserve_bindings) {
    (void)options;
    (void)preserve_bindings;
}

__attribute__((visibility("default")))
void shaderc_compile_options_set_max_id_bound(
    shaderc_compile_options_t options, uint32_t max_id_bound) {
    (void)options;
    (void)max_id_bound;
}

__attribute__((visibility("default")))
void shaderc_compile_options_set_vulkan_rules_relaxed(
    shaderc_compile_options_t options, bool enable) {
    (void)options;
    (void)enable;
}

/* SPIRV-Tools optional / reducer / fuzzer compat stubs for LWJGL 3.4.3 SPV.Functions */
__attribute__((visibility("default")))
void spvValidatorOptionsSetAllowOffsetTextureOperand(void* options, bool val) {
    (void)options; (void)val;
}

__attribute__((visibility("default")))
void spvValidatorOptionsSetAllowVulkan32BitBitwise(void* options, bool val) {
    (void)options; (void)val;
}

__attribute__((visibility("default"))) void* spvReducerOptionsCreate(void) { return NULL; }
__attribute__((visibility("default"))) void spvReducerOptionsDestroy(void* o) { (void)o; }
__attribute__((visibility("default"))) void spvReducerOptionsSetStepLimit(void* o, uint32_t v) { (void)o; (void)v; }
__attribute__((visibility("default"))) void spvReducerOptionsSetFailOnValidationError(void* o, bool v) { (void)o; (void)v; }
__attribute__((visibility("default"))) void spvReducerOptionsSetTargetFunction(void* o, uint32_t v) { (void)o; (void)v; }

__attribute__((visibility("default"))) void* spvFuzzerOptionsCreate(void) { return NULL; }
__attribute__((visibility("default"))) void spvFuzzerOptionsDestroy(void* o) { (void)o; }
__attribute__((visibility("default"))) void spvFuzzerOptionsEnableReplayValidation(void* o) { (void)o; }
__attribute__((visibility("default"))) void spvFuzzerOptionsSetRandomSeed(void* o, uint32_t v) { (void)o; (void)v; }
__attribute__((visibility("default"))) void spvFuzzerOptionsSetReplayRange(void* o, int32_t v) { (void)o; (void)v; }
__attribute__((visibility("default"))) void spvFuzzerOptionsSetShrinkerStepLimit(void* o, uint32_t v) { (void)o; (void)v; }
__attribute__((visibility("default"))) void spvFuzzerOptionsEnableFuzzerPassValidation(void* o) { (void)o; }
__attribute__((visibility("default"))) void spvFuzzerOptionsEnableAllPasses(void* o) { (void)o; }
