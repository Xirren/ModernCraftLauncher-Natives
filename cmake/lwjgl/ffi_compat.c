#include <ffi.h>
#include <stdlib.h>
#include <string.h>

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
    ffi_cif cif;
    ffi_type **arg_types;
} ffi_call_plan;

ffi_call_plan *ffi_call_plan_alloc(ffi_cif *cif) {
    if (cif == NULL) {
        return NULL;
    }
    ffi_call_plan *p = (ffi_call_plan *)malloc(sizeof(ffi_call_plan));
    if (p == NULL) {
        return NULL;
    }
    p->cif = *cif;
    p->arg_types = NULL;
    if (cif->nargs > 0 && cif->arg_types != NULL) {
        size_t bytes = (size_t)cif->nargs * sizeof(ffi_type *);
        p->arg_types = (ffi_type **)malloc(bytes);
        if (p->arg_types == NULL) {
            free(p);
            return NULL;
        }
        memcpy(p->arg_types, cif->arg_types, bytes);
        p->cif.arg_types = p->arg_types;
    }
    return p;
}

void ffi_call_plan_invoke(ffi_call_plan *plan, void (*fn)(void), void *rvalue, void **avalue) {
    if (plan != NULL) {
        ffi_call(&plan->cif, fn, rvalue, avalue);
    }
}

void ffi_call_plan_free(ffi_call_plan *plan) {
    if (plan != NULL) {
        free(plan->arg_types);
        free(plan);
    }
}

size_t ffi_call_plan_size(ffi_call_plan *plan) {
    if (plan == NULL) {
        return 0;
    }
    return sizeof(ffi_call_plan) + (size_t)plan->cif.nargs * sizeof(ffi_type *);
}
