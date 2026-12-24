"""Let the legacy two small heads import their own module also named evaluate."""
from pathlib import Path
import sys
import drive

if __name__ == '__main__':
    key, root = sys.argv[1:]
    assert __debug__ and key in ('kev','zh')
    assert sys.modules.pop('evaluate') is drive.local
    drive.drive(key, Path(root).resolve())
