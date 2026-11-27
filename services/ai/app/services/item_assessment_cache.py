"""Bounded, short-lived routing cache. Stores no image bytes or cloud findings."""
import copy
import hashlib
import json
import time
from collections import OrderedDict
from threading import Lock

_cache = OrderedDict()
_lock = Lock()


def key(request, signature):
    return hashlib.sha256(json.dumps([signature, request.expected_category, request.expected_subcategory,
        request.expected_product_type, request.expected_condition,
        [(hashlib.sha256(row.content_base64.encode()).hexdigest(), row.content_type) for row in request.images]],
        sort_keys=True).encode()).hexdigest()


def remember(request, decision, signature):
    identifier = key(request, signature)
    with _lock:
        _cache[identifier] = (time.monotonic(), copy.deepcopy(decision))
        _cache.move_to_end(identifier)
        while len(_cache) > 128:
            _cache.popitem(last=False)


def lookup(request, signature):
    identifier = key(request, signature)
    with _lock:
        entry = _cache.get(identifier)
        if entry and time.monotonic() - entry[0] < 300:
            return copy.deepcopy(entry[1])
        _cache.pop(identifier, None)
        return None
