// The server renders the content of some modals only while they are open. After a
// lost connection it starts anew and has to be told which ones these are.
// `page` is the element that connects. It is empty when navigating to a new page,
// and missing when LiveView only builds the address of the socket.
export const openModals = page =>
  [...(page?.querySelectorAll("[data-modal]") ?? [])]
    .filter(modal => getComputedStyle(modal).display !== "none")
    .map(modal => modal.id)
