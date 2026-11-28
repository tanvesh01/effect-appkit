export function KestrelRecording() {
  const images = `${import.meta.env.BASE_URL}images/`
  return <video controls playsInline preload="none" width="100%"
    poster={`${images}kestrel-workspace.png`} src={`${images}kestrel-workspace.mp4`}
    aria-label="From Naples to the Alps: filters, bookings, and packing in dark and light mode" />
}
