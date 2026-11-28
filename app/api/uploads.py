"""Safe storage for user-uploaded images."""

import shutil
import uuid
from pathlib import Path

from fastapi import UploadFile

import app.config as config

# Uploads are served back from /uploads on the app's own origin, so the
# extension decides the Content-Type. Anything outside this set (e.g. .html,
# .svg) would let an upload run script in a viewer's session.
_IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".webp", ".heic", ".heif"}


def save_image_upload(image: UploadFile, default_name: str = "upload.jpg") -> Path:
    suffix = Path(image.filename or default_name).suffix.lower()
    if suffix not in _IMAGE_SUFFIXES:
        suffix = ".jpg"
    # Read at call time so tests (and config reloads) can redirect uploads.
    destination = config.UPLOAD_DIR / "{0}{1}".format(uuid.uuid4().hex, suffix)
    with destination.open("wb") as buffer:
        shutil.copyfileobj(image.file, buffer)
    return destination


def discard_upload(path: Path) -> None:
    try:
        path.unlink()
    except OSError:
        pass
