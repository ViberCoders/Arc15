"""Writes the plists and icons. Usage: resources.py <bundle resources dir> <package root>
Run with --artwork to redraw addon/arc15.png and docs/icon.png."""
import os
import plistlib
import sys
from math import pi

import cairocffi as cairo

DOMAIN = 'com.0utlier.arc15'
CHANGED = DOMAIN + '/changed'
VERSION = '1.0.0'


def group(label=None, footer=None):
    d = {'cell': 'PSGroupCell'}
    if label: d['label'] = label
    if footer: d['footerText'] = footer
    return d


def pref(cell, key, default, **extra):
    return dict(cell=cell, key=key, default=default, defaults=DOMAIN, PostNotification=CHANGED, **extra)


def segment(key, titles, values):
    return pref('PSSegmentCell', key, values[0], validTitles=titles, validValues=values)


def slider(key, default, low, high):
    return pref('PSSliderCell', key, default, min=low, max=high, showValue=True)


def button(label, action):
    return {'cell': 'PSButtonCell', 'label': label, 'action': action}


ROOT = {'title': 'ARC15', 'items': [
    group(footer='Choose buttons for ARC'),
    {'cell': 'PSLinkCell', 'label': 'Buttons', 'detail': 'A15ButtonsController'},
    group('Corner'),
    segment('verticalPosition', ['Bottom', 'Top'], ['bottom', 'top']),
    segment('horizontalPosition', ['Left', 'Right'], ['left', 'right']),
    pref('PSSwitchCell', 'lockscreenOnly', False, label='Lock Screen Only'),
    group('Drag Distance', 'How far to swipe before the arc is fully open. Default is 60.'),
    slider('maxDragDistance', 60., 20., 120.),
    group('Active Area', 'How much of the edge responds, as a percentage of its width. Default is 25.'),
    slider('activeAreaWidth', 25., 5., 100.),
    group('Sensitivity', 'How far from the edge a swipe can start. Default is 2.5.'),
    slider('sensitivity', 2.5, 1., 5.),
    group('Backup', 'Importing replaces your current buttons and settings.'),
    button('Export', 'exportPrefs'),
    button('Import', 'importPrefs'),
    group('Troubleshooting', 'Original Arc by @Muirey03 on X'),
    button('Copy Diagnostic Log', 'copyLog'),
    button('Reset to Defaults', 'resetAll'),
]}
INFO = {
    'CFBundleDevelopmentRegion': 'en', 'CFBundleExecutable': 'ARC15Prefs', 'CFBundleIdentifier': DOMAIN + '.prefs',
    'CFBundleInfoDictionaryVersion': '6.0', 'CFBundleName': 'ARC15Prefs', 'CFBundlePackageType': 'BNDL',
    'CFBundleShortVersionString': VERSION, 'CFBundleVersion': '1', 'NSPrincipalClass': 'A15RootListController',
    'MinimumOSVersion': '15.0', 'CFBundleSupportedPlatforms': ['iPhoneOS'],
}
ENTRY = {'entry': {'bundle': 'ARC15Prefs', 'cell': 'PSLinkCell', 'detail': 'A15RootListController',
                   'icon': 'icon.png', 'isController': True, 'label': 'ARC15'}}
FILTER = {'Filter': {'Bundles': ['com.apple.springboard']}}


def write_plist(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f: plistlib.dump(obj, f)


def write_icon(path, size, rounded=True):
    """A sweep opening from the corner over the number 15, on a 100-unit square."""
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    c = cairo.Context(s)
    c.scale(size / 100, size / 100)
    if rounded:
        r = 22.4
        for i, (x, y) in enumerate(((100 - r, r), (100 - r, 100 - r), (r, 100 - r), (r, r))):
            c.arc(x, y, r, (i - 1) * pi / 2, i * pi / 2)
        c.close_path()
        c.clip()
    g = cairo.LinearGradient(0, 0, 100, 100)
    g.add_color_stop_rgb(0, .99, .50, .28); g.add_color_stop_rgb(1, .80, .13, .42)
    c.set_source(g); c.paint()
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    c.set_source_rgb(1, 1, 1); c.set_line_width(11)
    c.arc(14, 86, 66, -pi / 2 + .02, -.02); c.stroke()
    c.set_line_cap(cairo.LINE_CAP_ROUND); c.set_line_join(cairo.LINE_JOIN_ROUND); c.set_line_width(8)
    c.translate(16, 85); c.scale(.84, .84); c.translate(-16, -85)
    c.move_to(16.5, 54.5); c.line_to(24, 48.5); c.line_to(24, 82); c.stroke()          # 1
    c.move_to(56, 49); c.line_to(39.5, 49); c.line_to(38, 63)                           # 5
    c.curve_to(42, 59.6, 58, 58, 58, 71); c.curve_to(58, 84.5, 42, 84.5, 37, 78.5); c.stroke()
    os.makedirs(os.path.dirname(path) or '.', exist_ok=True)
    s.write_to_png(path)


if __name__ == '__main__':
    if sys.argv[1:] == ['--artwork']:
        write_icon('addon/arc15.png', 180, rounded=False)
        write_icon('docs/icon.png', 512)
        sys.exit()
    bundle, package = sys.argv[1:3]
    write_plist(bundle + '/Root.plist', ROOT)
    write_plist(bundle + '/Info.plist', INFO)
    write_plist(package + '/Library/PreferenceLoader/Preferences/ARC15.plist', ENTRY)
    write_plist(package + '/Library/MobileSubstrate/DynamicLibraries/ARC15.plist', FILTER)
    for size, name in ((29, 'icon.png'), (58, 'icon@2x.png'), (87, 'icon@3x.png')):
        write_icon(f'{bundle}/{name}', size)
