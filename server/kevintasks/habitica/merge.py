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
        agreed = first_agreed(in_habitica)
    merged = {}
    for name in FIELDS:
        ours, theirs = getattr(in_kevin, name), getattr(in_habitica, name)
        is_ours_changed = ours != getattr(agreed, name)
        merged[name] = ours if is_ours_changed else theirs
    merged["checklist"] = _merge_checklists(
        agreed.checklist, in_kevin.checklist, in_habitica.checklist)
    new_agreed = dataclasses.replace(in_kevin, **merged)
    return _changes(in_kevin, new_agreed), _changes(in_habitica, new_agreed), new_agreed


def first_agreed(in_habitica):
    """Returns what two tasks that were never compared agree on. Our values then win,
    and the items of both checklists stay."""
    return dataclasses.replace(in_habitica, checklist=())


def agreed_after_sending(agreed, ours, sent):
    """Returns what both sides agree on once our changes arrived. ours is our side
    from before that, and sent holds the changes.

    When Habitica writes one of our values in another way, that is its change then.
    Otherwise we would send ours again in each round."""
    if "checklist" not in sent:
        return dataclasses.replace(agreed, **sent)
    our_items = {item.id: item for item in ours.checklist}
    sent_items = {item.id: item for item in sent["checklist"]}
    checklist = []
    for item in agreed.checklist:
        our_item, sent_item = our_items.pop(item.id, None), sent_items.get(item.id)
        if our_item is not None and sent_item is not None:
            item = _agree_on_item(item, our_item, sent_item)
        checklist.append(item)
    # What is new here is there too now. What is new there is no part of this yet.
    checklist += [item for item in our_items.values() if item.id in sent_items]
    return dataclasses.replace(agreed, **{**sent, "checklist": tuple(checklist)})


def _agree_on_item(agreed_item, our_item, sent_item):
    """Returns an item with what we changed. A change from Habitica that went back
    along with it is not here yet."""
    is_text_ours = our_item.text == sent_item.text
    is_tick_ours = our_item.is_ticked == sent_item.is_ticked
    return dataclasses.replace(
        agreed_item,
        text=our_item.text if is_text_ours else agreed_item.text,
        is_ticked=our_item.is_ticked if is_tick_ours else agreed_item.is_ticked)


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
