/* Calls raw callbacks of either half with the C compiler's convention. */
typedef struct { int x, y; } Pair;
typedef struct { float a, b, c, d; } F4;
typedef struct { double d; long long l; } DL;
typedef struct { long long a, b, c, d, e; } Big;

int shim_pair(void *cb, Pair p) { return ((int (*)(Pair))cb)(p); }
double shim_mixed(void *cb, Big b, F4 f, DL v) { return ((double (*)(Big, F4, DL))cb)(b, f, v); }
Big shim_big(void *cb, long long k) { return ((Big (*)(long long))cb)(k); }
