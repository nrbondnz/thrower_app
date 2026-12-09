"""PROTOTYPE (ticket 15, round 10): perspective-correct rings.

The app maps a picture point to a ring through the board's outer ellipse, with
the inner rings as the same ellipse scaled in 0.2 steps. Under perspective the
inner rings are not scaled copies (their centres shift towards the camera), so
a throw near a line can land in the wrong ring even with a perfect cut: the
true cut scored that way is right on only 96.8% of the photo-real throws.

Here the board's plane is recovered from its outer ellipse and the camera's
focal length (phones report it): the plane normal that makes the back-projected
ellipse a circle. Two normals do; the one whose circle centre projects nearest
the bull is kept. A picture point is then put on that plane and its distance
from the centre, over the outer radius, gives the ring.

Uses only what the locked board gives (ellipse, bull) and the camera's focal
length; nothing from the simulator.
"""
import math

import numpy as np
from scipy.optimize import minimize


class RingMap:
    def __init__(self, centre, radii, angle_deg, bull, focal, principal):
        self.f = float(focal)
        self.p = np.asarray(principal, float)
        cx, cy = centre
        a, b = radii
        t = math.radians(angle_deg)
        s = np.linspace(0, 2 * math.pi, 90, endpoint=False)
        ex = cx + a * np.cos(s) * math.cos(t) - b * np.sin(s) * math.sin(t)
        ey = cy + a * np.cos(s) * math.sin(t) + b * np.sin(s) * math.cos(t)
        self.rays = self._rays(ex, ey)
        best = []
        for start in [(0.4, 0.0), (-0.4, 0.0), (0.0, 0.4), (0.0, -0.4), (0.3, 0.3), (-0.3, -0.3), (0.3, -0.3), (-0.3, 0.3)]:
            r = minimize(self._residual, start, method="Nelder-Mead", options={"xatol": 1e-7, "fatol": 1e-12, "maxiter": 4000})
            best.append((r.fun, tuple(r.x)))
        # Keep distinct minima with a near-zero residual; choose by the bull.
        cands = []
        for fun, x in sorted(best):
            if fun > 1e-6:
                continue
            n = self._normal(x)
            if all(np.dot(n, c[0]) < 0.9999 for c in cands):
                cands.append((n, self._circle(n)))
        if not cands:
            fun, x = min(best)
            n = self._normal(x)
            cands = [(n, self._circle(n))]
        bull = np.asarray(bull, float)

        def miss(c):
            ctr = c[1][0]
            proj = self.p + self.f * ctr[:2] / ctr[2]
            return np.hypot(*(proj - bull))

        self.n, (self.c, self.R) = min(cands, key=miss)
        self.candidates = len(cands)

    def _rays(self, x, y):
        return np.stack([np.asarray(x, float) - self.p[0], np.asarray(y, float) - self.p[1], np.full(np.shape(x), self.f)], -1)

    @staticmethod
    def _normal(x):
        tx, ty = x
        n = np.array([math.sin(tx), math.sin(ty) * math.cos(tx), -math.cos(tx) * math.cos(ty)])
        return n / np.linalg.norm(n)

    def _onplane(self, rays, n):
        return rays / (rays @ n)[..., None] * -1.0  # plane n.X = -1 (in front of the camera)

    def _circle(self, n):
        P = self._onplane(self.rays, n)
        ctr = P.mean(0)
        # Least-squares circle in the plane: centre minimising radius spread.
        u = np.cross(n, [1.0, 0, 0])
        if np.linalg.norm(u) < 1e-6:
            u = np.cross(n, [0, 1.0, 0])
        u /= np.linalg.norm(u)
        v = np.cross(n, u)
        q = np.stack([(P - ctr) @ u, (P - ctr) @ v], -1)
        A = np.column_stack([2 * q, np.ones(len(q))])
        sol, *_ = np.linalg.lstsq(A, (q ** 2).sum(1), rcond=None)
        c2 = sol[:2]
        R = math.sqrt(sol[2] + c2 @ c2)
        return ctr + c2[0] * u + c2[1] * v, R

    def _residual(self, x):
        n = self._normal(x)
        P = self._onplane(self.rays, n)
        if not np.all(np.isfinite(P)) or np.any(P[:, 2] <= 0):
            return 1e3
        c, R = self._circle(n)
        d = np.linalg.norm(P - c, axis=1)
        return float(np.var(d / R))

    def radius(self, x, y):
        """Distance from the board's centre over the outer ring's radius."""
        P = self._onplane(self._rays(np.atleast_1d(x), np.atleast_1d(y)), self.n)
        return np.linalg.norm(P - self.c, axis=1) / self.R

    def ring(self, x, y):
        r = self.radius(x, y)
        return np.where(r >= 1, 0, 5 - np.floor(r / 0.2).astype(int))

    def score_cut(self, a, b, steps=24, reach=0.0):
        """The higher-ring rule: the best ring the cut line touches. reach (board radii, 0.01 is
        about 1 px) counts a cut that stops just short of a line as touching it: the blade has a
        width, so its edge meets the line before the cut's centre line does (round 11)."""
        t = np.linspace(0, 1, steps + 1)
        x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
        if reach <= 0:
            return int(self.ring(x, y).max())
        r = np.maximum(self.radius(x, y) - reach, 0)
        return int(np.where(r >= 1, 0, 5 - np.floor(r / 0.2).astype(int)).max())


def flat_ring(centre, radii, angle_deg, x, y):
    """The app's mapping: the outer ellipse scaled in 0.2 steps."""
    cx, cy = centre
    A, B = radii
    t = math.radians(angle_deg)
    dx, dy = x - cx, y - cy
    u = dx * math.cos(t) + dy * math.sin(t)
    v = -dx * math.sin(t) + dy * math.cos(t)
    r = math.hypot(u / A, v / B)
    return 0 if r >= 1 else 5 - int(r / 0.2)


def ringmap_for_key(key, hfov_deg=None):
    """The ring map for a photo-real set's answer key (crop of a 1920x1080 frame, or 3840x2160)."""
    b = key["board"]
    x0, y0 = key["box"][0], key["box"][1]
    fw, fh = key.get("frame", [1920, 1080])
    hfov = hfov_deg if hfov_deg is not None else key["camera"]["hfovDeg"]
    f = (fw / 2) / math.tan(math.radians(hfov / 2))
    return RingMap(b["centre"], b["outerRadii"], b["angleDeg"], b["bull"], f, (fw / 2 - x0, fh / 2 - y0))
