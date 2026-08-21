import { NavLink } from "react-router";

function navLinkClass({ isActive }: { isActive: boolean }) {
    return [
        "text-sm font-medium px-1 py-0.5 border-b-2 transition-colors",
        isActive
            ? "text-blue-700 border-blue-600"
            : "text-gray-600 border-transparent hover:text-blue-600 hover:border-blue-300",
    ].join(" ");
}

export function AppHeader() {
    return (
        <div className="border-b bg-white">
            <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8 py-2 flex items-center justify-between gap-4">
                <h1 className="text-lg font-semibold shrink-0">Wulpus</h1>
                <nav className="flex items-center gap-6">
                    <NavLink to="/" end className={navLinkClass}>
                        Dashboard
                    </NavLink>
                    <NavLink to="/data" className={navLinkClass}>
                        Recorded logs
                    </NavLink>
                    <NavLink to="/playback" className={navLinkClass}>
                        Offline viewer
                    </NavLink>
                </nav>
            </div>
        </div>
    );
}
