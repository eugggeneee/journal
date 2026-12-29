"""One exact capture identity per platform, device and physical orientation."""

# Android screenrecord may reduce resolution, never crop. Use integral 2/3 scale
# for Pixel 10; Pixel Tablet uses 1/2 screen size (1280x800). iOS retains all
# device pixels. All values are checked against the existing native screenshot
# hardware contract and the actual video stream.
PROFILES = {
    ('ios','phone-portrait'): ('iPhone 17',(1206,2622),(1206,2622)),
    ('ios','phone-landscape'): ('iPhone 17',(2622,1206),(2622,1206)),
    ('ios','tablet-landscape'): ('iPad (A16)',(2360,1640),(2360,1640)),
    ('android','phone-portrait'): ('Pixel 10',(1080,2424),(720,1616)),
    ('android','phone-landscape'): ('Pixel 10',(2424,1080),(1616,720)),
    ('android','tablet-landscape'): ('Pixel Tablet',(2560,1600),(1280,800)),
}


def profile(platform, selected):
    if (platform,selected) not in PROFILES:
        raise ValueError('Unknown platform/profile combination')
    model,native,video=PROFILES[platform,selected]
    return {'model':model,'nativeFramebuffer':native,'encodedFramebuffer':video,
            'orientation':'portrait' if selected=='phone-portrait' else 'landscape'}


def artifact_prefix(identity):
    return f"journal-video-{identity['platform']}-{identity['profile']}-{identity['theme']}-{identity['key']}-a"


# The exact historical stable v1.1.0 predates the compact landscape recipe.
# Real Flutter host route tests at 2622×1206/3.0 found a 28px schedule RenderFlex
# overflow in light and dark. Never alter its archived source or waive it.
INCOMPATIBLE = {
    ('007c3efcec2b79f11f93aa5964d01253cf65dcfd','ios','phone-landscape'):
        'Published stable v1.1.0 compact iPhone landscape has a schedule layout overflow; use portrait or a compatible later release',
}


def require_compatible(source, platform, selected):
    issue=INCOMPATIBLE.get((source,platform,selected))
    if issue:raise ValueError(issue)
