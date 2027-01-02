"""What a driver asks of the window, as single steps that each platform's launcher performs in order.

('focus', 'window' or 'root'), ('move', x, y), ('down' or 'up', button), ('keydown' or 'keyup' or 'key', name), ('sleep', seconds),
('show', 'minimized' or 'restored')
"""


def hold(key, seconds):
    return [('keydown', key), ('sleep', seconds), ('keyup', key)]


def step(event):
    action = event['action']
    if action == 'focus':
        return [('focus', 'root'), ('sleep', .8), ('focus', 'window')]
    if action in ('leave', 'return'):
        return [('focus', 'root' if action == 'leave' else 'window')]
    if action in ('minimized', 'restored'):
        return [('show', action)]
    if action == 'held':
        # A key, if any, while the button is down.
        key = hold(event['key'], event['hold']) if 'key' in event else []
        return [('move', event['x'], event['y']), ('sleep', .3), ('down', 1), ('sleep', .3), *key, ('sleep', event['rest']), ('up', 1)]
    if action == 'key':
        return hold(event['choice'], event['hold'])
    if action == 'taps':
        # As fast as a slow client takes them. A press goes to what the frame before found under the cursor, and a press
        # and its release within one frame would be lost.
        return [s for x, y in event['points'] for s in (('move', x, y), ('sleep', .25), ('down', 1), ('sleep', .14), ('up', 1), ('sleep', .04))]
    out = [('move', event['x'], event['y']), ('sleep', .3)]
    if action == 'hover':
        return out
    button = 3 if action == 'right' else 1
    out.append(('down', button))
    if action == 'drag':
        out += [('sleep', .35), ('move', event['toX'], event['toY']), ('sleep', .4)]
    elif action != 'tap':
        out.append(('sleep', .18))
    return [*out, ('up', button)]


def gesture(event, number):
    """The older drivers: one gesture between two window images. Without a position it is a choice of speed."""
    action = event.get('action')
    if action == 'key':
        return hold(event['choice'], event['hold'])
    # The speed routes use a 640×360 window.
    x, y = (event['x'], event['y']) if 'x' in event else ({'1': 541, '4': 558, 'native': 582}[str(event['choice'])], 222)
    if action == 'hover':
        return [('move', x, y), ('sleep', .55)]
    if action in ('menu', 'blur'):
        away = [('key', 'Escape')] if action == 'menu' else [('focus', 'root')]
        back = [] if action == 'menu' else [('sleep', .2), ('focus', 'window')]
        return [('move', x, y), ('sleep', .2), ('down', 1), ('sleep', .35), *away, ('sleep', .55), ('up', 1), *back]
    # The one-card draw is shorter than a full-window PNG encode on some hosts.
    quick = action == 'quick'
    table = event['choice'] in ('blind', 'card', 'discard') or 'action' in event
    button = {'right': 3, 'larger': 4, 'smaller': 5}.get(action, 1)
    out = [('move', x, y), ('sleep', .2 if table and not quick else 0), ('down', button)]
    if action == 'drag':
        out += [('sleep', .35), ('move', event['toX'], event['toY']), ('sleep', .35)]
    elif not quick:
        out.append(('sleep', .12))
    return [*out, ('up', button)]


# The speed routes start in compact mode: open the panel before the first choice.
EXPAND = [('move', 616, 117), ('down', 1), ('up', 1), ('sleep', .35)]
