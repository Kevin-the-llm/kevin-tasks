"""Brings together what changed on both sides since they last agreed.

A field that only one side changed goes to the other. When both changed it, our
value wins.
"""

import dataclasses

FIELDS = ("title", "notes", "day", "difficulty", "schedule")


def merge(agreed, in_kevin, in_habitica):
    """Compares two SharedFields with those that both sides had before.

    Returns the changes for Kevin, those for Habitica, and what both have after
    that. agreed is None for two tasks that were never compared."""
    if agreed is None:
        # Our values win, and the items of both checklists stay.
        agreed = dataclasses.replace(in_habitica, checklist=())
    merged = {}
    for name in FIELDS:
        ours, theirs = getattr(in_kevin, name), getattr(in_habitica, name)
        is_ours_changed = ours != getattr(agreed, name)
        merged[name] = ours if is_ours_changed else theirs
    merged["checklist"] = _merge_checklists(
        agreed.checklist, in_kevin.checklist, in_habitica.checklist)
    new_agreed = dataclasses.replace(in_kevin, **merged)
    return _changes(in_kevin, new_agreed), _changes(in_habitica, new_agreed), new_agreed


def _changes(before, after):
    """Returns the fields that differ, with their new values."""
    changes = {}
    for name in (*FIELDS, "checklist"):
        if getattr(before, name) != getattr(after, name):
            changes[name] = getattr(after, name)
    return changes


def _merge_checklists(agreed, ours, theirs):
    """Merges two checklists item by item. An item that one side deleted is gone."""
    agreed_by_id = {item.id: item for item in agreed}
    ours_by_id = {item.id: item for item in ours}
    theirs_by_id = {item.id: item for item in theirs}
    merged = []
    for item_id in _merge_order(agreed, ours, theirs):
        our_item, their_item = ours_by_id.get(item_id), theirs_by_id.get(item_id)
        if our_item is not None and their_item is not None:
            merged.append(_merge_item(agreed_by_id.get(item_id, their_item), our_item, their_item))
        elif item_id not in agreed_by_id:
            # One side added it.
            merged.append(our_item or their_item)
    return tuple(merged)


def _merge_item(agreed_item, our_item, their_item):
    """Merges the text and the tick of one item."""
    text = our_item.text if our_item.text != agreed_item.text else their_item.text
    is_ticked = their_item.is_ticked
    if our_item.is_ticked != agreed_item.is_ticked:
        is_ticked = our_item.is_ticked
    return dataclasses.replace(our_item, text=text, is_ticked=is_ticked)


def _merge_order(agreed, ours, theirs):
    """Returns the ids of both sides in the order that changed, or in ours. Those that
    only the other side has come last."""
    agreed_ids = [item.id for item in agreed]
    our_ids = [item.id for item in ours]
    their_ids = [item.id for item in theirs]
    first_ids, last_ids = our_ids, their_ids
    if not _is_reordered(agreed_ids, our_ids) and _is_reordered(agreed_ids, their_ids):
        first_ids, last_ids = their_ids, our_ids
    return first_ids + [item_id for item_id in last_ids if item_id not in first_ids]


def _is_reordered(agreed_ids, new_ids):
    """Returns whether the items that are still there have another order."""
    kept_before = [item_id for item_id in agreed_ids if item_id in new_ids]
    kept_now = [item_id for item_id in new_ids if item_id in agreed_ids]
    return kept_before != kept_now
