#include <ffi.h>
#include <stdlib.h>

const char *ffi_get_version(void) {
    return "3.4.8";
}

unsigned long ffi_get_version_number(void) {
    return 30408UL;
}

ffi_abi ffi_get_default_abi(void) {
    return FFI_DEFAULT_ABI;
}

size_t ffi_get_closure_size(void) {
    return sizeof(ffi_closure);
}

typedef struct ffi_call_plan {
    ffi_cif *cif;
} ffi_call_plan;

ffi_call_plan *ffi_call_plan_alloc(ffi_cif *cif) {
    ffi_call_plan *p = (ffi_call_plan *)malloc(sizeof(ffi_call_plan));
    if (p) p->cif = cif;
    return p;
}

void ffi_call_plan_invoke(ffi_call_plan *plan, void (*fn)(void), void *rvalue, void **avalue) {
    if (plan && plan->cif) {
        ffi_call(plan->cif, fn, rvalue, avalue);
    }
}

void ffi_call_plan_free(ffi_call_plan *plan) {
    free(plan);
}

size_t ffi_call_plan_size(ffi_call_plan *plan) {
    (void)plan;
    return sizeof(ffi_call_plan);
}
