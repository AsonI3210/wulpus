import { AppHeader } from "../AppHeader";
import { OfflineViewer } from "./OfflineViewer";

export function PlaybackPage() {
    return (
        <div className="min-h-screen bg-gray-50 text-gray-900">
            <AppHeader />
            <main className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8 py-3">
                <OfflineViewer />
            </main>
        </div>
    );
}
