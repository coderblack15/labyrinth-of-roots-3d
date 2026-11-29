# Plain silhouettes for a foe with no painting, from the 2D game's foe-face fallbacks
# (index.html FACE_SVG), lightened to read on a dark piece.
# Created by: Adrian Blackshire and Claude.
extends RefCounted

const SVG := {
	"person": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="256" height="256"><rect width="64" height="64" fill="#2a1f19"/><path d="M32 10c-9 0-15 8-15 17 0 6 3 10 6 12-8 3-14 9-15 19h48c-1-10-7-16-15-19 3-2 6-6 6-12 0-9-6-17-15-17z" fill="#c9b28a" stroke="#5a3a2c" stroke-width="1.5"/><path d="M19 26c3-9 23-11 26 0-4-3-22-3-26 0z" fill="#4a2c25"/><circle cx="27" cy="29" r="1.6" fill="#e68a76"/><circle cx="37" cy="29" r="1.6" fill="#e68a76"/></svg>',
	"beast": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="256" height="256"><rect width="64" height="64" fill="#2a1f19"/><path d="M10 46c4-14 12-24 22-26 4-8 10-10 14-10l-2 8c5 2 9 6 10 12l-6-2c0 6-3 12-9 16l2 8-8-4c-4 2-9 2-13 0l-6 4 1-8c-2-1-4-0-5 2z" fill="#c9b28a" stroke="#5a3a2c" stroke-width="1.5"/><circle cx="41" cy="27" r="2.2" fill="#e8a24a"/><path d="M47 37l4 3-5 1" fill="none" stroke="#c9b9a6" stroke-width="1.4"/></svg>',
	"pack": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="256" height="256"><rect width="64" height="64" fill="#2a1f19"/><g fill="#c9b28a" stroke="#5a3a2c" stroke-width="1.3"><path d="M6 52c2-10 7-15 12-16 3-5 7-6 9-6l-1 5c3 1 5 4 6 8l-4-1c0 4-2 7-6 9z"/><path d="M30 50c2-10 7-15 12-16 3-5 7-6 9-6l-1 5c3 1 5 4 6 8l-4-1c0 4-2 7-6 9z"/><path d="M18 32c2-8 6-12 10-13 2-4 6-5 8-5l-1 4c3 1 4 3 5 6l-3-1c0 3-2 6-5 7z"/></g><circle cx="22" cy="40" r="1.5" fill="#e8a24a"/><circle cx="46" cy="38" r="1.5" fill="#e8a24a"/><circle cx="33" cy="20" r="1.3" fill="#e8a24a"/></svg>',
}
