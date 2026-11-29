/* SPDX-License-Identifier: GPL-3.0-or-later
 * NSMapTable, NSHashTable and NSPointerArray (freemac 1.221, Ferry 0.45.0),
 * written for freemac from Apple's public documentation of the three
 * classes and of NSPointerFunctionsOptions.
 *
 * A table is a hash table of chained entries, each in memory of its own so
 * that a weak reference to its key or value stays at one address. A weak
 * slot is the runtime's zeroing weak reference: once its object is gone the
 * entry counts as gone too, and is taken out the next time the table looks
 * at it. An entry keeps the hash its key had when it went in. */
#import "FInternal.h"

/* ---- one slot: how it holds what it is given, and how it compares -------------------- */

/* What a slot is to do: its options, and the functions an NSPointerFunctions
 * may give in place of the ones the options imply (freemac 1.NEXT, Skim's
 * tables keyed by rectangles, ranges and strings whatever their case). */
struct pf {
    NSPointerFunctionsOptions o;
    NSUInteger (*hash)(const void *item, NSUInteger (*size)(const void *item));
    BOOL (*isEqual)(const void *item1, const void *item2, NSUInteger (*size)(const void *item));
    NSUInteger (*size)(const void *item);
    NSString *(*description)(const void *item);
    void (*relinquish)(const void *item, NSUInteger (*size)(const void *item));
    void *(*acquire)(const void *src, NSUInteger (*size)(const void *item), BOOL shouldCopy);
    /* a table NSCreateMapTable made: its callbacks, given the table (freemac 1.NEXT, BibDesk) */
    const NSMapTableKeyCallBacks *kcb;
    const NSMapTableValueCallBacks *vcb;
    NSMapTable *owner;
};
static struct pf pf_of(NSPointerFunctionsOptions o) { return (struct pf){.o = o}; }

static NSUInteger memory_of(NSPointerFunctionsOptions o) { return o & 0xff; }
static NSUInteger personality_of(NSPointerFunctionsOptions o) { return o & 0xff00; }
static BOOL weak_memory(NSPointerFunctionsOptions o)
{
    return memory_of(o) == NSPointerFunctionsWeakMemory || memory_of(o) == NSPointerFunctionsZeroingWeakMemory;
}
static BOOL holds_objects(NSPointerFunctionsOptions o)
{
    NSUInteger p = personality_of(o);
    return memory_of(o) != NSPointerFunctionsOpaqueMemory && memory_of(o) != NSPointerFunctionsMallocMemory &&
           (p == NSPointerFunctionsObjectPersonality || p == NSPointerFunctionsObjectPointerPersonality);
}
/* the bytes a struct-personality item has (its size function says) */
static NSUInteger struct_size(const struct pf *f, const void *p)
{
    return personality_of(f->o) == NSPointerFunctionsStructPersonality && f->size && p ? f->size(p) : 0;
}

static void check_options(NSPointerFunctionsOptions o)
{
    if (memory_of(o) == NSPointerFunctionsMachVirtualMemory)
        FRaise(NSInvalidArgumentException, @"*** pointer functions options %#lx are not supported here", (unsigned long)o);
}

/* Puts a value in a slot as the options and functions say. */
static void slot_clear(void **slot, const struct pf *f);
static void slot_store(void **slot, void *value, const struct pf *f)
{
    NSPointerFunctionsOptions o = f->o;
    if (f->kcb || f->vcb) {
        void (*retain)(NSMapTable *, const void *) = f->kcb ? f->kcb->retain : f->vcb->retain;
        void (*release)(NSMapTable *, void *) = f->kcb ? f->kcb->release : f->vcb->release;
        void *old = *slot;
        if (retain)
            retain(f->owner, value);
        *slot = value;
        if (release && old)
            release(f->owner, old);
        return;
    }
    if (weak_memory(o)) {
        objc_storeWeak((id *)slot, (id)value);
        return;
    }
    if (*slot == value && !(o & NSPointerFunctionsCopyIn))
        return;
    void *old = *slot;
    if (f->acquire && value) {
        value = f->acquire(value, f->size, (o & NSPointerFunctionsCopyIn) != 0);
    } else if (holds_objects(o)) {
        id v = (id)value;
        value = (o & NSPointerFunctionsCopyIn) ? [v copyWithZone:NULL] : [v retain];
    } else if ((o & NSPointerFunctionsCopyIn) && value) {
        NSUInteger n = personality_of(o) == NSPointerFunctionsCStringPersonality ? strlen(value) + 1
                                                                                  : struct_size(f, value);
        if (n) {
            void *copy = malloc(n);
            memcpy(copy, value, n);
            value = copy;
        }
    }
    *slot = old;
    slot_clear(slot, f);
    *slot = value;
}

/* What a slot holds now, autoreleased if it is a weak object; NULL once it's gone. */
static void *slot_load(void **slot, const struct pf *f)
{
    if (weak_memory(f->o))
        return objc_loadWeak((id *)slot);
    return *slot;
}

static void slot_clear(void **slot, const struct pf *f)
{
    NSPointerFunctionsOptions o = f->o;
    if (f->kcb || f->vcb) {
        void (*release)(NSMapTable *, void *) = f->kcb ? f->kcb->release : f->vcb->release;
        if (release && *slot)
            release(f->owner, *slot);
    } else if (weak_memory(o))
        objc_storeWeak((id *)slot, nil);
    else if (f->relinquish && *slot)
        f->relinquish(*slot, f->size);
    else if (holds_objects(o))
        [(id)*slot release];
    else if (memory_of(o) == NSPointerFunctionsMallocMemory)
        free(*slot);
    *slot = NULL;
}

static NSUInteger hash_of(void *p, const struct pf *f)
{
    if (f->kcb)
        return f->kcb->hash ? f->kcb->hash(f->owner, p) : ((NSUInteger)p >> 4 ^ (NSUInteger)p);
    if (f->hash)
        return f->hash(p, f->size);
    switch (personality_of(f->o)) {
    case NSPointerFunctionsObjectPersonality: return p ? [(id)p hash] : 0;
    case NSPointerFunctionsCStringPersonality: {
        NSUInteger h = 5381;
        for (const unsigned char *s = p; s && *s; s++)
            h = h * 33 + *s;
        return h;
    }
    case NSPointerFunctionsStructPersonality: {
        NSUInteger h = 5381, n = struct_size(f, p);
        for (const unsigned char *s = p; n--; s++)
            h = h * 33 + *s;
        return h;
    }
    default: return (NSUInteger)p >> 4 ^ (NSUInteger)p;
    }
}

static BOOL same(void *a, void *b, const struct pf *f)
{
    if (a == b)
        return YES;
    if (f->kcb)
        return f->kcb->isEqual ? f->kcb->isEqual(f->owner, a, b) : NO;
    if (!a || !b)
        return NO;
    if (f->isEqual)
        return f->isEqual(a, b, f->size);
    switch (personality_of(f->o)) {
    case NSPointerFunctionsObjectPersonality: return [(id)a isEqual:(id)b];
    case NSPointerFunctionsCStringPersonality: return strcmp(a, b) == 0;
    case NSPointerFunctionsStructPersonality: {
        NSUInteger n = struct_size(f, a);
        return n && n == struct_size(f, b) && !memcmp(a, b, n);
    }
    default: return NO;
    }
}

static id describe(void *p, const struct pf *f)
{
    NSPointerFunctionsOptions o = f->o;
    if (f->kcb || f->vcb) {
        NSString *(*d)(NSMapTable *, const void *) = f->kcb ? f->kcb->describe : f->vcb->describe;
        return d ? d(f->owner, p) : [NSString stringWithFormat:@"%p", p];
    }
    if (holds_objects(o) || weak_memory(o))
        return (id)p;
    if (f->description && p)
        return f->description(p);
    if (personality_of(o) == NSPointerFunctionsCStringPersonality)
        return [NSString stringWithUTF8String:p];
    if (personality_of(o) == NSPointerFunctionsIntegerPersonality)
        return [NSString stringWithFormat:@"%ld", (long)p];
    return [NSString stringWithFormat:@"%p", p];
}

/* ---- NSPointerFunctions --------------------------------------------------------------- */

@implementation NSPointerFunctions {
@public
    struct pf _f;
}
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options
{
    check_options(options);
    if ((self = [super init]))
        _f = pf_of(options);
    return self;
}
- (instancetype)init { return [self initWithOptions:NSPointerFunctionsStrongMemory]; }
+ (NSPointerFunctions *)pointerFunctionsWithOptions:(NSPointerFunctionsOptions)options
{
    return [[[self alloc] initWithOptions:options] autorelease];
}
- (id)copyWithZone:(NSZone *)zone
{
    NSPointerFunctions *c = [[NSPointerFunctions alloc] initWithOptions:_f.o];
    c->_f = _f;
    return c;
}
- (NSUInteger (*)(const void *, NSUInteger (*)(const void *)))hashFunction { return _f.hash; }
- (void)setHashFunction:(NSUInteger (*)(const void *, NSUInteger (*)(const void *)))fn { _f.hash = fn; }
- (BOOL (*)(const void *, const void *, NSUInteger (*)(const void *)))isEqualFunction { return _f.isEqual; }
- (void)setIsEqualFunction:(BOOL (*)(const void *, const void *, NSUInteger (*)(const void *)))fn { _f.isEqual = fn; }
- (NSUInteger (*)(const void *))sizeFunction { return _f.size; }
- (void)setSizeFunction:(NSUInteger (*)(const void *))fn { _f.size = fn; }
- (NSString *(*)(const void *))descriptionFunction { return _f.description; }
- (void)setDescriptionFunction:(NSString *(*)(const void *))fn { _f.description = fn; }
- (void (*)(const void *, NSUInteger (*)(const void *)))relinquishFunction { return _f.relinquish; }
- (void)setRelinquishFunction:(void (*)(const void *, NSUInteger (*)(const void *)))fn { _f.relinquish = fn; }
- (void *(*)(const void *, NSUInteger (*)(const void *), BOOL))acquireFunction { return _f.acquire; }
- (void)setAcquireFunction:(void *(*)(const void *, NSUInteger (*)(const void *), BOOL))fn { _f.acquire = fn; }
- (BOOL)usesStrongWriteBarrier { return memory_of(_f.o) == NSPointerFunctionsStrongMemory; }
- (void)setUsesStrongWriteBarrier:(BOOL)flag {}
- (BOOL)usesWeakReadAndWriteBarriers { return weak_memory(_f.o); }
- (void)setUsesWeakReadAndWriteBarriers:(BOOL)flag {}
@end

static struct pf pf_from(NSPointerFunctions *functions)
{
    return functions ? functions->_f : pf_of(NSPointerFunctionsStrongMemory);
}
static NSPointerFunctions *functions_for(const struct pf *f)
{
    NSPointerFunctions *p = [NSPointerFunctions pointerFunctionsWithOptions:f->o];
    p->_f = *f;
    return p;
}

/* ---- the table both classes are made on --------------------------------------------- */

struct entry {
    struct entry *next;
    NSUInteger hash;
    void *key, *value;
};

struct table {
    struct entry **buckets;
    NSUInteger nbuckets, count;
    struct pf keys, values;
    BOOL hasValues;   /* a hash table's entries have none */
    unsigned long mutations;
};

static void table_init(struct table *t, struct pf keys, const struct pf *values, NSUInteger capacity)
{
    check_options(keys.o);
    t->keys = keys;
    t->hasValues = values != NULL;
    if (values) {
        check_options(values->o);
        t->values = *values;
    }
    t->nbuckets = 16;
    while (t->nbuckets < capacity)
        t->nbuckets *= 2;
    t->buckets = calloc(t->nbuckets, sizeof *t->buckets);
    t->count = 0;
}

static BOOL entry_dead(struct table *t, struct entry *e)
{
    if (weak_memory(t->keys.o) && !slot_load(&e->key, &t->keys))
        return YES;
    return t->hasValues && weak_memory(t->values.o) && !slot_load(&e->value, &t->values);
}

static void entry_free(struct table *t, struct entry *e)
{
    slot_clear(&e->key, &t->keys);
    if (t->hasValues)
        slot_clear(&e->value, &t->values);
    free(e);
    t->count--;
    t->mutations++;
}

/* Takes the entries whose weak key or value has gone out of the table. */
static void table_prune(struct table *t)
{
    if (!weak_memory(t->keys.o) && (!t->hasValues || !weak_memory(t->values.o)))
        return;
    for (NSUInteger i = 0; i < t->nbuckets; i++)
        for (struct entry **p = &t->buckets[i]; *p;) {
            struct entry *e = *p;
            if (entry_dead(t, e)) {
                *p = e->next;
                entry_free(t, e);
            } else {
                p = &e->next;
            }
        }
}

static struct entry **table_find(struct table *t, void *key, NSUInteger h)
{
    for (struct entry **p = &t->buckets[h & (t->nbuckets - 1)]; *p;) {
        struct entry *e = *p;
        if (entry_dead(t, e)) {
            *p = e->next;
            entry_free(t, e);
            continue;
        }
        if (e->hash == h && same(slot_load(&e->key, &t->keys), key, &t->keys))
            return p;
        p = &e->next;
    }
    return NULL;
}

static void table_grow(struct table *t)
{
    NSUInteger n = t->nbuckets * 2;
    struct entry **b = calloc(n, sizeof *b);
    for (NSUInteger i = 0; i < t->nbuckets; i++)
        for (struct entry *e = t->buckets[i], *next; e; e = next) {
            next = e->next;
            e->next = b[e->hash & (n - 1)];
            b[e->hash & (n - 1)] = e;
        }
    free(t->buckets);
    t->buckets = b;
    t->nbuckets = n;
}

static void table_set(struct table *t, void *key, void *value)
{
    NSUInteger h = hash_of(key, &t->keys);
    struct entry **p = table_find(t, key, h);
    if (p) {
        if (t->hasValues)
            slot_store(&(*p)->value, value, &t->values);
        t->mutations++;
        return;
    }
    if (t->count >= t->nbuckets)
        table_grow(t);
    struct entry *e = calloc(1, sizeof *e);
    e->hash = h;
    slot_store(&e->key, key, &t->keys);
    if (t->hasValues)
        slot_store(&e->value, value, &t->values);
    e->next = t->buckets[h & (t->nbuckets - 1)];
    t->buckets[h & (t->nbuckets - 1)] = e;
    t->count++;
    t->mutations++;
}

static void table_remove(struct table *t, void *key)
{
    struct entry **p = table_find(t, key, hash_of(key, &t->keys));
    if (p) {
        struct entry *e = *p;
        *p = e->next;
        entry_free(t, e);
    }
}

static void table_clear(struct table *t)
{
    for (NSUInteger i = 0; i < t->nbuckets; i++) {
        for (struct entry *e = t->buckets[i], *next; e; e = next) {
            next = e->next;
            entry_free(t, e);
        }
        t->buckets[i] = NULL;
    }
}

/* The live keys (or values), as objects, for enumerating. */
static NSArray *table_list(struct table *t, BOOL values)
{
    table_prune(t);
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:t->count];
    for (NSUInteger i = 0; i < t->nbuckets; i++)
        for (struct entry *e = t->buckets[i]; e; e = e->next) {
            void *p = values ? slot_load(&e->value, &t->values) : slot_load(&e->key, &t->keys);
            id o = describe(p, values ? &t->values : &t->keys);
            if (o)
                [a addObject:o];
        }
    return a;
}

/* ---- NSMapTable ----------------------------------------------------------------------- */

@implementation NSMapTable {
    struct table _t;
    NSMapTableKeyCallBacks _kcb;
    NSMapTableValueCallBacks _vcb;
}

- (instancetype)initWithKeyOptions:(NSPointerFunctionsOptions)keyOptions
                      valueOptions:(NSPointerFunctionsOptions)valueOptions
                          capacity:(NSUInteger)initialCapacity
{
    if ((self = [super init])) {
        struct pf values = pf_of(valueOptions);
        table_init(&_t, pf_of(keyOptions), &values, initialCapacity);
    }
    return self;
}
- (instancetype)initWithKeyPointerFunctions:(NSPointerFunctions *)keyFunctions
                      valuePointerFunctions:(NSPointerFunctions *)valueFunctions
                                   capacity:(NSUInteger)initialCapacity
{
    if ((self = [super init])) {
        struct pf values = pf_from(valueFunctions);
        table_init(&_t, pf_from(keyFunctions), &values, initialCapacity);
    }
    return self;
}
- (NSPointerFunctions *)keyPointerFunctions { return functions_for(&_t.keys); }
- (NSPointerFunctions *)valuePointerFunctions { return functions_for(&_t.values); }
- (instancetype)init
{
    return [self initWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsStrongMemory
                           capacity:0];
}
- (void)dealloc
{
    table_clear(&_t);
    free(_t.buckets);
    [super dealloc];
}
+ (NSMapTable *)mapTableWithKeyOptions:(NSPointerFunctionsOptions)keyOptions
                          valueOptions:(NSPointerFunctionsOptions)valueOptions
{
    return [[[self alloc] initWithKeyOptions:keyOptions valueOptions:valueOptions capacity:0] autorelease];
}
+ (NSMapTable *)strongToStrongObjectsMapTable
{
    return [self mapTableWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsStrongMemory];
}
+ (NSMapTable *)weakToStrongObjectsMapTable
{
    return [self mapTableWithKeyOptions:NSPointerFunctionsWeakMemory valueOptions:NSPointerFunctionsStrongMemory];
}
+ (NSMapTable *)strongToWeakObjectsMapTable
{
    return [self mapTableWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsWeakMemory];
}
+ (NSMapTable *)weakToWeakObjectsMapTable
{
    return [self mapTableWithKeyOptions:NSPointerFunctionsWeakMemory valueOptions:NSPointerFunctionsWeakMemory];
}
+ (id)mapTableWithStrongToStrongObjects { return [self strongToStrongObjectsMapTable]; }
+ (id)mapTableWithWeakToStrongObjects { return [self weakToStrongObjectsMapTable]; }
+ (id)mapTableWithStrongToWeakObjects { return [self strongToWeakObjectsMapTable]; }
+ (id)mapTableWithWeakToWeakObjects { return [self weakToWeakObjectsMapTable]; }

- (id)objectForKey:(id)aKey
{
    if (!aKey)
        return nil;
    struct entry **p = table_find(&_t, aKey, hash_of(aKey, &_t.keys));
    return p ? (id)slot_load(&(*p)->value, &_t.values) : nil;
}
- (void)setObject:(id)anObject forKey:(id)aKey
{
    if (!aKey)
        FRaise(NSInvalidArgumentException, @"*** -[NSMapTable setObject:forKey:]: key is nil");
    if (!anObject)
        table_remove(&_t, aKey);
    else
        table_set(&_t, aKey, anObject);
}
- (void)removeObjectForKey:(id)aKey
{
    if (aKey)
        table_remove(&_t, aKey);
}
- (void)removeAllObjects { table_clear(&_t); }
- (NSUInteger)count
{
    table_prune(&_t);
    return _t.count;
}
- (NSEnumerator *)keyEnumerator { return [table_list(&_t, NO) objectEnumerator]; }
- (NSEnumerator *)objectEnumerator { return [table_list(&_t, YES) objectEnumerator]; }
- (NSDictionary *)dictionaryRepresentation
{
    table_prune(&_t);
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity:_t.count];
    for (NSUInteger i = 0; i < _t.nbuckets; i++)
        for (struct entry *e = _t.buckets[i]; e; e = e->next) {
            id k = describe(slot_load(&e->key, &_t.keys), &_t.keys);
            id v = describe(slot_load(&e->value, &_t.values), &_t.values);
            if (k && v)
                [d setObject:v forKey:k];
        }
    return d;
}
- (id)copyWithZone:(NSZone *)zone
{
    NSMapTable *m = _t.keys.kcb ? [[NSMapTable alloc] ferryInitWithKeyCallBacks:_kcb valueCallBacks:_vcb
                                                                        capacity:_t.count]
                                : [[NSMapTable alloc] initWithKeyPointerFunctions:functions_for(&_t.keys)
                                                            valuePointerFunctions:functions_for(&_t.values)
                                                                         capacity:_t.count];
    for (NSUInteger i = 0; i < _t.nbuckets; i++)
        for (struct entry *e = _t.buckets[i]; e; e = e->next)
            if (!entry_dead(&_t, e))
                table_set(&m->_t, slot_load(&e->key, &_t.keys), slot_load(&e->value, &_t.values));
    return m;
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained *)buffer
                                    count:(NSUInteger)len
{
    /* a list of the keys made when the enumeration starts, kept in extra[0] */
    if (state->state == 0)
        state->extra[0] = (unsigned long)table_list(&_t, NO);
    return [(NSArray *)state->extra[0] countByEnumeratingWithState:state objects:buffer count:len];
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"NSMapTable %@", [self dictionaryRepresentation]];
}
/* for NSMapMember, NSMapInsertIfAbsent and NSMapInsert */
- (BOOL)ferryMember:(const void *)key key:(void **)originalKey value:(void **)value
{
    struct entry **p = (key || _t.keys.kcb) ? table_find(&_t, (void *)key, hash_of((void *)key, &_t.keys)) : NULL;
    if (!p)
        return NO;
    if (originalKey)
        *originalKey = slot_load(&(*p)->key, &_t.keys);
    if (value)
        *value = slot_load(&(*p)->value, &_t.values);
    return YES;
}
- (void)ferryInsert:(const void *)key value:(const void *)value { table_set(&_t, (void *)key, (void *)value); }
- (const void *)ferryNotAKey { return _t.keys.kcb ? _t.keys.kcb->notAKeyMarker : NULL; }
- (void)ferryRemove:(const void *)key { table_remove(&_t, (void *)key); }
/* a copy of the pairs, key then value, for an enumeration; malloc'd */
- (NSUInteger)ferryPairs:(void ***)out
{
    table_prune(&_t);
    void **pairs = malloc((2 * _t.count + 1) * sizeof *pairs);
    NSUInteger n = 0;
    for (NSUInteger i = 0; i < _t.nbuckets; i++)
        for (struct entry *e = _t.buckets[i]; e; e = e->next) {
            pairs[2 * n] = slot_load(&e->key, &_t.keys);
            pairs[2 * n + 1] = slot_load(&e->value, &_t.values);
            n++;
        }
    *out = pairs;
    return n;
}
- (instancetype)ferryInitWithKeyCallBacks:(NSMapTableKeyCallBacks)k valueCallBacks:(NSMapTableValueCallBacks)v
                                 capacity:(NSUInteger)capacity
{
    if ((self = [super init])) {
        _kcb = k;
        _vcb = v;
        struct pf keys = pf_of(NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality);
        struct pf values = keys;
        keys.kcb = &_kcb, keys.owner = self;
        values.vcb = &_vcb, values.owner = self;
        table_init(&_t, keys, &values, capacity);
    }
    return self;
}
@end

/* The functions over map and hash tables (freemac 1.NEXT, Skim), from
 * Apple's documentation of NSMapTable and NSHashTable. */
void *NSMapGet(NSMapTable *table, const void *key)
{
    void *value = NULL;
    return [table ferryMember:key key:NULL value:&value] ? value : NULL;
}
void NSMapInsert(NSMapTable *table, const void *key, const void *value)
{
    if (key == [table ferryNotAKey])
        FRaise(NSInvalidArgumentException, @"*** NSMapInsert(): key is NULL");
    [table ferryInsert:key value:value];
}
void NSMapInsertKnownAbsent(NSMapTable *table, const void *key, const void *value)
{
    if ([table ferryMember:key key:NULL value:NULL])
        FRaise(NSInvalidArgumentException, @"*** NSMapInsertKnownAbsent(): key is in the table");
    NSMapInsert(table, key, value);
}
void *NSMapInsertIfAbsent(NSMapTable *table, const void *key, const void *value)
{
    void *old = NULL;
    if ([table ferryMember:key key:&old value:NULL])
        return old;
    NSMapInsert(table, key, value);
    return NULL;
}
void NSMapRemove(NSMapTable *table, const void *key) { [table ferryRemove:key]; }
BOOL NSMapMember(NSMapTable *table, const void *key, void **originalKey, void **value)
{
    return [table ferryMember:key key:originalKey value:value];
}
NSUInteger NSCountMapTable(NSMapTable *table) { return [table count]; }
void NSResetMapTable(NSMapTable *table) { [table removeAllObjects]; }
void NSFreeMapTable(NSMapTable *table) { [table release]; }

/* tables made with callbacks, as before NSPointerFunctions (freemac 1.NEXT,
 * BibDesk): the callbacks are given the table and do the work themselves */
NSMapTable *NSCreateMapTableWithZone(NSMapTableKeyCallBacks keyCallBacks, NSMapTableValueCallBacks valueCallBacks,
                                     NSUInteger capacity, NSZone *zone)
{
    (void)zone;
    return [[NSMapTable alloc] ferryInitWithKeyCallBacks:keyCallBacks valueCallBacks:valueCallBacks capacity:capacity];
}
NSMapTable *NSCreateMapTable(NSMapTableKeyCallBacks keyCallBacks, NSMapTableValueCallBacks valueCallBacks,
                             NSUInteger capacity)
{
    return NSCreateMapTableWithZone(keyCallBacks, valueCallBacks, capacity, NULL);
}
NSMapTable *NSCopyMapTableWithZone(NSMapTable *table, NSZone *zone)
{
    (void)zone;
    return [table copy];
}
NSMapEnumerator NSEnumerateMapTable(NSMapTable *table)
{
    void **pairs = NULL;
    NSUInteger n = [table ferryPairs:&pairs];
    return (NSMapEnumerator){0, n, pairs};
}
BOOL NSNextMapEnumeratorPair(NSMapEnumerator *e, void **key, void **value)
{
    if (!e || !e->_bs || e->_pi >= e->_si)
        return NO;
    void **pairs = e->_bs;
    if (key)
        *key = pairs[2 * e->_pi];
    if (value)
        *value = pairs[2 * e->_pi + 1];
    e->_pi++;
    return YES;
}
void NSEndMapTableEnumeration(NSMapEnumerator *e)
{
    if (e) {
        free(e->_bs);
        e->_bs = NULL;
    }
}

/* the callbacks Foundation offers */
static NSUInteger cb_ptr_hash(NSMapTable *t, const void *p) { return (NSUInteger)p >> 4 ^ (NSUInteger)p; }
static BOOL cb_ptr_equal(NSMapTable *t, const void *a, const void *b) { return a == b; }
static NSUInteger cb_obj_hash(NSMapTable *t, const void *p) { return [(id)p hash]; }
static BOOL cb_obj_equal(NSMapTable *t, const void *a, const void *b) { return a == b || [(id)a isEqual:(id)b]; }
static void cb_obj_retain(NSMapTable *t, const void *p) { [(id)p retain]; }
static void cb_obj_release(NSMapTable *t, void *p) { [(id)p release]; }
static void cb_free(NSMapTable *t, void *p) { free(p); }
static NSString *cb_obj_describe(NSMapTable *t, const void *p) { return [(id)p description]; }
static NSString *cb_int_describe(NSMapTable *t, const void *p) { return [NSString stringWithFormat:@"%ld", (long)p]; }
static NSString *cb_ptr_describe(NSMapTable *t, const void *p) { return [NSString stringWithFormat:@"%p", p]; }

const NSMapTableKeyCallBacks NSIntegerMapKeyCallBacks = {cb_ptr_hash, cb_ptr_equal, NULL, NULL, cb_int_describe,
                                                         (const void *)NSNotAnIntegerMapKey};
const NSMapTableKeyCallBacks NSIntMapKeyCallBacks = {cb_ptr_hash, cb_ptr_equal, NULL, NULL, cb_int_describe,
                                                     (const void *)(intptr_t)NSNotAnIntMapKey};
const NSMapTableKeyCallBacks NSNonOwnedPointerMapKeyCallBacks = {cb_ptr_hash, cb_ptr_equal, NULL, NULL,
                                                                 cb_ptr_describe, NULL};
const NSMapTableKeyCallBacks NSNonOwnedPointerOrNullMapKeyCallBacks = {cb_ptr_hash, cb_ptr_equal, NULL, NULL,
                                                                       cb_ptr_describe, (const void *)-1};
const NSMapTableKeyCallBacks NSNonRetainedObjectMapKeyCallBacks = {cb_obj_hash, cb_obj_equal, NULL, NULL,
                                                                   cb_obj_describe, NULL};
const NSMapTableKeyCallBacks NSObjectMapKeyCallBacks = {cb_obj_hash, cb_obj_equal, cb_obj_retain, cb_obj_release,
                                                        cb_obj_describe, NULL};
const NSMapTableKeyCallBacks NSOwnedPointerMapKeyCallBacks = {cb_ptr_hash, cb_ptr_equal, NULL, cb_free,
                                                              cb_ptr_describe, NULL};
const NSMapTableValueCallBacks NSIntegerMapValueCallBacks = {NULL, NULL, cb_int_describe};
const NSMapTableValueCallBacks NSIntMapValueCallBacks = {NULL, NULL, cb_int_describe};
const NSMapTableValueCallBacks NSNonOwnedPointerMapValueCallBacks = {NULL, NULL, cb_ptr_describe};
const NSMapTableValueCallBacks NSNonRetainedObjectMapValueCallBacks = {NULL, NULL, cb_obj_describe};
const NSMapTableValueCallBacks NSObjectMapValueCallBacks = {cb_obj_retain, cb_obj_release, cb_obj_describe};
const NSMapTableValueCallBacks NSOwnedPointerMapValueCallBacks = {NULL, cb_free, cb_ptr_describe};

/* ---- NSHashTable ---------------------------------------------------------------------- */

@implementation NSHashTable {
    struct table _t;
}

- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options capacity:(NSUInteger)initialCapacity
{
    if ((self = [super init]))
        table_init(&_t, pf_of(options), NULL, initialCapacity);
    return self;
}
- (instancetype)initWithPointerFunctions:(NSPointerFunctions *)functions capacity:(NSUInteger)initialCapacity
{
    if ((self = [super init]))
        table_init(&_t, pf_from(functions), NULL, initialCapacity);
    return self;
}
- (NSPointerFunctions *)pointerFunctions { return functions_for(&_t.keys); }
- (instancetype)init { return [self initWithOptions:NSPointerFunctionsStrongMemory capacity:0]; }
- (void)dealloc
{
    table_clear(&_t);
    free(_t.buckets);
    [super dealloc];
}
+ (NSHashTable *)hashTableWithOptions:(NSPointerFunctionsOptions)options
{
    return [[[self alloc] initWithOptions:options capacity:0] autorelease];
}
+ (NSHashTable *)weakObjectsHashTable { return [self hashTableWithOptions:NSPointerFunctionsWeakMemory]; }
+ (id)hashTableWithWeakObjects { return [self weakObjectsHashTable]; }

- (NSUInteger)count
{
    table_prune(&_t);
    return _t.count;
}
- (id)member:(id)object
{
    if (!object)
        return nil;
    struct entry **p = table_find(&_t, object, hash_of(object, &_t.keys));
    return p ? (id)slot_load(&(*p)->key, &_t.keys) : nil;
}
- (BOOL)containsObject:(id)anObject { return [self member:anObject] != nil; }
- (void)addObject:(id)object
{
    if (object && ![self member:object])
        table_set(&_t, object, NULL);
}
- (void)removeObject:(id)object
{
    if (object)
        table_remove(&_t, object);
}
- (void)removeAllObjects { table_clear(&_t); }
- (NSArray *)allObjects { return table_list(&_t, NO); }
- (id)anyObject { return [[self allObjects] firstObject]; }
- (NSEnumerator *)objectEnumerator { return [[self allObjects] objectEnumerator]; }
- (NSSet *)setRepresentation { return [NSSet setWithArray:[self allObjects]]; }
- (BOOL)intersectsHashTable:(NSHashTable *)other
{
    for (id o in [self allObjects])
        if ([other containsObject:o])
            return YES;
    return NO;
}
- (BOOL)isSubsetOfHashTable:(NSHashTable *)other
{
    for (id o in [self allObjects])
        if (![other containsObject:o])
            return NO;
    return YES;
}
- (BOOL)isEqualToHashTable:(NSHashTable *)other
{
    return [self count] == [other count] && [self isSubsetOfHashTable:other];
}
- (BOOL)isEqual:(id)other
{
    return other == self || ([other isKindOfClass:[NSHashTable class]] && [self isEqualToHashTable:other]);
}
- (NSUInteger)hash { return [self count]; }
- (void)unionHashTable:(NSHashTable *)other
{
    for (id o in [other allObjects])
        [self addObject:o];
}
- (void)minusHashTable:(NSHashTable *)other
{
    for (id o in [other allObjects])
        [self removeObject:o];
}
- (void)intersectHashTable:(NSHashTable *)other
{
    for (id o in [self allObjects])
        if (![other containsObject:o])
            [self removeObject:o];
}
- (id)copyWithZone:(NSZone *)zone
{
    NSHashTable *h = [[NSHashTable alloc] initWithPointerFunctions:functions_for(&_t.keys) capacity:_t.count];
    for (id o in [self allObjects])
        [h addObject:o];
    return h;
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained *)buffer
                                    count:(NSUInteger)len
{
    if (state->state == 0)
        state->extra[0] = (unsigned long)[self allObjects];
    return [(NSArray *)state->extra[0] countByEnumeratingWithState:state objects:buffer count:len];
}
- (NSString *)description { return [NSString stringWithFormat:@"NSHashTable %@", [self allObjects]]; }
@end

void *NSHashGet(NSHashTable *table, const void *pointer) { return [table member:(id)pointer]; }
void NSHashInsert(NSHashTable *table, const void *pointer)
{
    if (!pointer)
        FRaise(NSInvalidArgumentException, @"*** NSHashInsert(): pointer is NULL");
    [table addObject:(id)pointer];
}
void NSHashRemove(NSHashTable *table, const void *pointer) { [table removeObject:(id)pointer]; }
NSUInteger NSCountHashTable(NSHashTable *table) { return [table count]; }
NSArray *NSAllHashTableObjects(NSHashTable *table) { return [table allObjects]; }

/* ---- NSPointerArray ---------------------------------------------------------------------- */

/* Each element in memory of its own, for the same reason as a table's entries. */
@implementation NSPointerArray {
    void ***_cells;
    NSUInteger _count, _cap;
    struct pf _f;
}

- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options
{
    check_options(options);
    if ((self = [super init]))
        _f = pf_of(options);
    return self;
}
- (instancetype)initWithPointerFunctions:(NSPointerFunctions *)functions
{
    if ((self = [super init]))
        _f = pf_from(functions);
    return self;
}
+ (NSPointerArray *)pointerArrayWithPointerFunctions:(NSPointerFunctions *)functions
{
    return [[[self alloc] initWithPointerFunctions:functions] autorelease];
}
- (NSPointerFunctions *)pointerFunctions { return functions_for(&_f); }
- (instancetype)init { return [self initWithOptions:NSPointerFunctionsStrongMemory]; }
- (void)dealloc
{
    for (NSUInteger i = 0; i < _count; i++) {
        slot_clear(_cells[i], &_f);
        free(_cells[i]);
    }
    free(_cells);
    [super dealloc];
}
+ (NSPointerArray *)pointerArrayWithOptions:(NSPointerFunctionsOptions)options
{
    return [[[self alloc] initWithOptions:options] autorelease];
}
+ (NSPointerArray *)strongObjectsPointerArray { return [self pointerArrayWithOptions:NSPointerFunctionsStrongMemory]; }
+ (NSPointerArray *)weakObjectsPointerArray { return [self pointerArrayWithOptions:NSPointerFunctionsWeakMemory]; }
+ (id)pointerArrayWithStrongObjects { return [self strongObjectsPointerArray]; }
+ (id)pointerArrayWithWeakObjects { return [self weakObjectsPointerArray]; }

static void check_index(NSPointerArray *self, NSUInteger index, NSUInteger count, SEL cmd)
{
    if (index >= count)
        FRaise(NSRangeException, @"*** -[NSPointerArray %s]: index (%lu) beyond bounds (%lu)", sel_getName(cmd),
               (unsigned long)index, (unsigned long)count);
}

- (NSUInteger)count { return _count; }
- (void)setCount:(NSUInteger)count
{
    while (_count > count) {
        _count--;
        slot_clear(_cells[_count], &_f);
        free(_cells[_count]);
    }
    while (_count < count)
        [self addPointer:NULL];
}
- (void *)pointerAtIndex:(NSUInteger)index
{
    check_index(self, index, _count, _cmd);
    return slot_load(_cells[index], &_f);
}
- (void)insertPointer:(void *)item atIndex:(NSUInteger)index
{
    check_index(self, index, _count + 1, _cmd);
    if (_count == _cap) {
        _cap = _cap ? _cap * 2 : 8;
        _cells = realloc(_cells, _cap * sizeof *_cells);
    }
    memmove(_cells + index + 1, _cells + index, (_count - index) * sizeof *_cells);
    _cells[index] = calloc(1, sizeof(void *));
    _count++;
    slot_store(_cells[index], item, &_f);
}
- (void)addPointer:(void *)pointer { [self insertPointer:pointer atIndex:_count]; }
- (void)removePointerAtIndex:(NSUInteger)index
{
    check_index(self, index, _count, _cmd);
    slot_clear(_cells[index], &_f);
    free(_cells[index]);
    memmove(_cells + index, _cells + index + 1, (_count - index - 1) * sizeof *_cells);
    _count--;
}
- (void)replacePointerAtIndex:(NSUInteger)index withPointer:(void *)item
{
    check_index(self, index, _count, _cmd);
    slot_store(_cells[index], item, &_f);
}
/* Takes out the NULL elements, those of gone weak objects included. */
- (void)compact
{
    for (NSUInteger i = _count; i > 0; i--)
        if (!slot_load(_cells[i - 1], &_f))
            [self removePointerAtIndex:i - 1];
}
- (NSArray *)allObjects
{
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:_count];
    for (NSUInteger i = 0; i < _count; i++) {
        void *p = slot_load(_cells[i], &_f);
        if (p)
            [a addObject:describe(p, &_f)];
    }
    return a;
}
- (id)copyWithZone:(NSZone *)zone
{
    NSPointerArray *c = [[NSPointerArray alloc] initWithPointerFunctions:functions_for(&_f)];
    for (NSUInteger i = 0; i < _count; i++)
        [c addPointer:slot_load(_cells[i], &_f)];
    return c;
}
/* NULL elements are enumerated as nil, as on a Mac. */
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained *)buffer
                                    count:(NSUInteger)len
{
    NSUInteger n = 0;
    while (state->state < _count && n < len)
        buffer[n++] = (id)slot_load(_cells[state->state++], &_f);
    state->itemsPtr = buffer;
    state->mutationsPtr = (unsigned long *)&_count;
    return n;
}
- (NSString *)description { return [NSString stringWithFormat:@"NSPointerArray %@", [self allObjects]]; }
@end
