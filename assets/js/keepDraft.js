// A keep_draft wrapper gets a new id when the saved value changes. LiveView then
// moves the old fields into the new wrapper, including what was typed in them.
export const KeepDraft = {
  mounted() {
    this.el.querySelectorAll("input, textarea").forEach(field => {
      field.value = field.defaultValue
    })
  },
}
