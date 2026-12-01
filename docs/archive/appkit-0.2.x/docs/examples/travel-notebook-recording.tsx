export function TravelNotebookRecording({ video, poster, label }: { video: string; poster: string; label: string }) {
  const images = `${import.meta.env.BASE_URL}images/`
  return <video controls playsInline preload="none" width="100%"
    poster={`${images}${poster}`} src={`${images}${video}`} aria-label={label} />
}
