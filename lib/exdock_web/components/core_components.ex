defmodule ExdockWeb.CoreComponents do
  @moduledoc """
  Provides core UI components.

  At first glance, this module may seem daunting, but its goal is to provide
  core building blocks for your application, such as modals, tables, and
  forms. The components consist mostly of markup and are well-documented
  with doc strings and declarative assigns. You may customize and style
  them in any way you want, based on your application growth and needs.

  The default components use Tailwind CSS, a utility-first CSS framework.
  See the [Tailwind CSS documentation](https://tailwindcss.com) to learn
  how to customize them or feel free to swap in another framework altogether.

  Icons are provided by [heroicons](https://heroicons.com). See `icon/1` for usage.
  """
  use Phoenix.Component

  alias Phoenix.LiveView.JS
  use Gettext, backend: ExdockWeb.Gettext

  @doc """
  Renders a modal.

  With a `title`, the modal gets the shared frame: a fixed header with the icon,
  title, count, and subtitle, above a body that scrolls. The frame names the
  dialog for screen readers and fills the screen on phones.

  Without a title the content brings its own header, labelled `ID-title` and
  `ID-description`. `layout={:bare}` also drops the padding.

  Opening a modal focuses its content rather than its first control, so a stray
  Enter cannot trigger an action. Mark a wrapper with `data-modal-focus` to
  focus the first field inside it instead.

  ## Examples

      <.modal id="node-settings" title="Node settings" icon="hero-server-stack">
        This is a modal.
      </.modal>

  JS commands may be passed to the `:on_cancel` to configure
  the closing/cancel event, for example:

      <.modal id="confirm" title="Confirm" on_cancel={JS.navigate(~p"/posts")}>
        This is another modal.
      </.modal>

  """
  attr :id, :string, required: true
  attr :show, :boolean, default: false
  attr :on_cancel, JS, default: %JS{}
  attr :max_width, :string, default: "max-w-4xl"
  attr :panel_class, :string, default: nil
  attr :layout, :atom, default: :plain, values: [:plain, :bare]
  attr :title, :string, default: nil
  attr :subtitle, :string, default: nil
  attr :icon, :string, default: nil
  attr :count, :integer, default: nil
  slot :inner_block, required: true

  def modal(assigns) do
    assigns =
      assigns
      |> assign(:on_cancel, JS.push(assigns.on_cancel, "hide_lazy_modal", value: %{"modal_id" => assigns.id}))
      |> assign(:layout, if(assigns.title, do: :framed, else: assigns.layout))
      |> assign(:described?, is_nil(assigns.title) or is_binary(assigns.subtitle))

    ~H"""
    <div
      id={@id}
      phx-mounted={@show && show_modal(@id)}
      phx-remove={hide_modal(@id)}
      data-cancel={JS.exec(@on_cancel, "phx-remove")}
      data-modal
      class="relative z-50 hidden"
    >
      <div id={"#{@id}-bg"} class="fixed inset-0 bg-black/55 backdrop-blur-sm transition-opacity" aria-hidden="true" />
      <div
        class="fixed inset-0 overflow-y-auto"
        aria-labelledby={"#{@id}-title"}
        aria-describedby={@described? && "#{@id}-description"}
        role="dialog"
        aria-modal="true"
        tabindex="0"
      >
        <div class={[
          "flex min-h-full items-center justify-center p-4 sm:p-6",
          @layout != :plain && "modal-viewport-framed"
        ]}>
          <div class={["w-full", @max_width]}>
            <.modal_focus_wrap
              id={"#{@id}-container"}
              phx_window_keydown={JS.exec("data-cancel", to: "##{@id}")}
              phx_key="escape"
              phx_click_away={JS.exec("data-cancel", to: "##{@id}")}
              class={[
                "relative hidden transition",
                if(@layout == :plain,
                  do:
                    "rounded-2xl border border-primary bg-primary-lighter p-6 text-high-visibility shadow-2xl shadow-black/25 ring-1 ring-black/5 sm:p-8",
                  else: "modal-panel"
                ),
                @panel_class
              ]}
            >
              <div :if={@layout != :framed} class="absolute right-4 top-4 z-20">
                <.modal_close id={@id} />
              </div>

              <div
                id={"#{@id}-content"}
                tabindex="-1"
                class={["modal-content-focus", @layout == :framed && "modal-frame"]}
              >
                <%= if @layout == :framed do %>
                  <header class="modal-frame-header">
                    <span :if={@icon} class="modal-frame-icon" aria-hidden="true">
                      <.icon name={@icon} class="size-5" />
                    </span>
                    <div class="min-w-0 flex-1">
                      <div class="flex items-center gap-2">
                        <h2 id={"#{@id}-title"} class="truncate text-lg font-semibold tracking-tight text-high-visibility">
                          {@title}
                        </h2>
                        <span :if={@count} class="modal-count">{@count}</span>
                      </div>
                      <p :if={@subtitle} id={"#{@id}-description"} class="text-xs leading-5 text-low-visibility">
                        {@subtitle}
                      </p>
                    </div>
                    <.modal_close id={@id} />
                  </header>
                  <div class="modal-frame-body">{render_slot(@inner_block)}</div>
                <% else %>
                  {render_slot(@inner_block)}
                <% end %>
              </div>
            </.modal_focus_wrap>
          </div>
        </div>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true

  defp modal_close(assigns) do
    ~H"""
    <button
      phx-click={JS.exec("data-cancel", to: "##{@id}")}
      type="button"
      class="flex-none self-start rounded-lg p-2 text-low-visibility transition-colors bg-hover text-hover-high-visibility"
      aria-label={gettext("close")}
    >
      <.icon name="hero-x-mark-solid" class="h-5 w-5" />
    </button>
    """
  end

  @doc """
  A destructive button that asks before it acts.

  The first click swaps it for Cancel and Confirm, with the focus on Cancel.
  `phx-value-*` attributes are sent with `event` once confirmed.
  """
  attr :id, :string, required: true, doc: "the id of the button that performs the action"
  attr :event, :string, required: true
  attr :label, :string, default: "Delete"
  attr :question, :string, default: nil
  attr :description, :string, required: true, doc: "what is deleted, for screen readers"
  attr :disabled, :boolean, default: false
  attr :solid?, :boolean, default: false
  attr :rest, :global

  def confirm_delete(assigns) do
    ~H"""
    <div class="inline-flex">
      <button
        id={"#{@id}-ask"}
        type="button"
        class="danger-button"
        data-solid={@solid?}
        disabled={@disabled}
        aria-label={@description}
        phx-click={
          JS.hide(to: "##{@id}-ask")
          |> JS.show(to: "##{@id}-confirm", display: "inline-flex")
          |> JS.focus(to: "##{@id}-cancel")
        }
      >
        <.icon name="hero-trash" class="size-3.5" /> {@label}
      </button>
      <div
        id={"#{@id}-confirm"}
        class="hidden items-center gap-1.5"
        role="group"
        aria-label={"#{@description}?"}
        phx-click-away={cancel_delete(@id)}
      >
        <span :if={@question} class="text-xs font-semibold text-high-visibility">{@question}</span>
        <button id={"#{@id}-cancel"} type="button" class="quiet-button" phx-click={cancel_delete(@id)}>Cancel</button>
        <button
          id={@id}
          type="button"
          class="danger-button"
          data-solid
          disabled={@disabled}
          aria-label={"Confirm: #{@description}"}
          phx-click={@event |> JS.push() |> cancel_delete(@id)}
          {@rest}
        >
          Confirm
        </button>
      </div>
    </div>
    """
  end

  defp cancel_delete(js \\ %JS{}, id) do
    js |> JS.hide(to: "##{id}-confirm") |> JS.show(to: "##{id}-ask", display: "inline-flex")
  end

  # Use the `modal_focus_wrap/1` function to reduce the diff on updates.
  defp modal_focus_wrap(assigns) do
    ExdockWeb.EfficientComponents.modal_focus_wrap(assigns)
  end

  @doc """
  Keeps what someone is typing when the page receives a live update.

  The fields inside are left alone until `saved`, the stored value they edit,
  changes. They are then replaced, which also clears them after a save.
  """
  attr :id, :string, required: true
  attr :saved, :any, required: true
  attr :rest, :global
  slot :inner_block, required: true

  def keep_draft(assigns) do
    ~H"""
    <div id={"#{@id}-#{:erlang.phash2(@saved)}"} phx-update="ignore" phx-hook="KeepDraft" {@rest}>{render_slot(@inner_block)}</div>
    """
  end

  @doc """
  Explains why a page has nothing to show and what to do next.
  """
  attr :id, :string, required: true
  attr :icon, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true
  slot :action

  def empty_state(assigns) do
    ~H"""
    <section
      id={@id}
      class="flex flex-col items-center rounded-xl border border-dashed border-primary px-6 py-14 text-center"
    >
      <.icon name={@icon} class="size-8 text-low-visibility" />
      <h2 class="mt-4 text-base font-semibold text-high-visibility">{@title}</h2>
      <p class="mt-1.5 max-w-md text-sm leading-6 text-low-visibility">{render_slot(@inner_block)}</p>
      <div :if={@action != []} class="mt-5">{render_slot(@action)}</div>
    </section>
    """
  end

  @doc """
  Renders flash notices.

  ## Examples

      <.flash kind={:info} flash={@flash} />
      <.flash kind={:info} phx-mounted={show("#flash")}>Welcome Back!</.flash>
  """
  attr :id, :string, doc: "the optional id of flash container"
  attr :flash, :map, default: %{}, doc: "the map of flash messages to display"
  attr :title, :string, default: nil
  attr :kind, :atom, values: [:info, :warning, :error], doc: "used for styling and flash lookup"
  attr :rest, :global, doc: "the arbitrary HTML attributes to add to the flash container"

  slot :inner_block, doc: "the optional inner block that renders the flash message"

  def flash(assigns) do
    assigns = assign_new(assigns, :id, fn -> "flash-#{assigns.kind}" end)

    ~H"""
    <div
      :if={msg = render_slot(@inner_block) || Phoenix.Flash.get(@flash, @kind)}
      id={@id}
      phx-click={JS.push("lv:clear-flash", value: %{key: @kind}) |> hide("##{@id}")}
      role="alert"
      class={[
        "fixed right-4 top-16 z-50 w-[calc(100%-2rem)] max-w-sm rounded-xl border bg-primary-lighter p-4 shadow-xl shadow-black/10 ring-1",
        @kind == :info && "border-emerald-500/40 text-success ring-emerald-500/20",
        @kind == :warning && "border-amber-500/40 text-warning ring-amber-500/20",
        @kind == :error && "border-red-500/40 text-error-two ring-red-500/20"
      ]}
      {@rest}
    >
      <p :if={@title} class="flex items-center gap-1.5 text-sm font-semibold leading-6">
        <.icon :if={@kind == :info} name="hero-information-circle-mini" class="h-4 w-4" />
        <.icon :if={@kind == :warning} name="hero-exclamation-triangle-mini" class="h-4 w-4" />
        <.icon :if={@kind == :error} name="hero-exclamation-circle-mini" class="h-4 w-4" /> {@title}
      </p>

      <p class="mt-1 text-sm leading-5 text-mid-visibility">{msg}</p>

      <button type="button" class="group absolute right-2 top-2 rounded-lg p-2 bg-hover" aria-label={gettext("close")}>
        <.icon name="hero-x-mark-solid" class="h-4 w-4 text-low-visibility group-hover:text-high-visibility" />
      </button>
    </div>
    """
  end

  @doc """
  Renders a simple form.

  ## Examples

      <.simple_form for={@form} phx-change="validate" phx-submit="save">
        <.input field={@form[:email]} label="Email"/>
        <.input field={@form[:username]} label="Username" />
        <:actions>
          <.button>Save</.button>
        </:actions>
      </.simple_form>
  """
  attr :for, :any, required: true, doc: "the data structure for the form"
  attr :as, :any, default: nil, doc: "the server side parameter to collect all input under"
  attr :bg_color, :string, default: "bg-transparent"

  attr :rest, :global,
    include: ~w(autocomplete name rel action enctype method novalidate target multipart),
    doc: "the arbitrary HTML attributes to apply to the form tag"

  slot :inner_block, required: true
  slot :actions, doc: "the slot for form actions, such as a submit button"

  def simple_form(assigns) do
    ~H"""
    <.form for={@for} as={@as} {@rest}>
      <div class={["space-y-6 rounded-xl", @bg_color]}>
        {render_slot(@inner_block)}
        <div :for={action <- @actions} class="mt-0 flex items-center justify-between gap-6">
          {render_slot(action)}
        </div>
      </div>
    </.form>
    """
  end

  @doc """
  Renders a button.

  ## Examples

      <.button>Send!</.button>
      <.button phx-click="go" class="ml-2">Send!</.button>
  """
  attr :type, :string, default: nil
  attr :class, :string, default: nil
  attr :rest, :global, include: ~w(disabled form name value)
  attr :bg_color, :string, default: "bg-primary-lighter"
  slot :inner_block, required: true

  def button(assigns) do
    ~H"""
    <button
      type={@type}
      class={[
        "phx-submit-loading:opacity-75 rounded-lg border border-primary border-primary-hover bg-hover py-2.5 px-3",
        "text-sm font-semibold leading-6 text-high-visibility shadow-sm transition-all active:translate-y-px disabled:cursor-not-allowed disabled:opacity-50",
        @class,
        @bg_color
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  @doc """
  Renders an input with label and error messages.

  A `Phoenix.HTML.FormField` may be passed as argument,
  which is used to retrieve the input name, id, and values.
  Otherwise all attributes may be passed explicitly.

  ## Types

  This function accepts all HTML input types, considering that:

    * You may also set `type="select"` to render a `<select>` tag

    * `type="checkbox"` is used exclusively to render boolean values

    * For live file uploads, see `Phoenix.Component.live_file_input/1`

  See https://developer.mozilla.org/en-US/docs/Web/HTML/Element/input
  for more information. Unsupported types, such as hidden and radio,
  are best written directly in your templates.

  ## Examples

      <.input field={@form[:email]} type="email" />
      <.input name="my-input" errors={["oh no!"]} />
  """
  attr :id, :any, default: nil
  attr :name, :any
  attr :label, :string, default: nil
  attr :value, :any
  attr :bg_color, :string, default: "bg-primary-lighter"
  attr :text_color, :string, default: ""
  attr :custom_classes, :string, default: ""

  attr :type, :string,
    default: "text",
    values: ~w(checkbox color date datetime-local email file hidden month number password
               range search select tel text textarea time url week)

  attr :field, Phoenix.HTML.FormField, doc: "a form field struct retrieved from the form, for example: @form[:email]"

  attr :errors, :list, default: []
  attr :checked, :boolean, doc: "the checked flag for checkbox inputs"
  attr :prompt, :string, default: nil, doc: "the prompt for select inputs"
  attr :options, :list, doc: "the options to pass to Phoenix.HTML.Form.options_for_select/2"
  attr :multiple, :boolean, default: false, doc: "the multiple flag for select inputs"

  attr :rest, :global, include: ~w(accept autocomplete capture cols disabled form list max maxlength min minlength
                multiple pattern placeholder readonly required rows size step)

  def input(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    errors = if Phoenix.Component.used_input?(field), do: field.errors, else: []

    assigns
    |> assign(field: nil, id: assigns.id || field.id)
    |> assign(:errors, Enum.map(errors, &translate_error(&1)))
    |> assign_new(:name, fn -> if assigns.multiple, do: field.name <> "[]", else: field.name end)
    |> assign_new(:value, fn -> field.value end)
    |> input()
  end

  def input(%{type: "checkbox"} = assigns) do
    assigns =
      assign_new(assigns, :checked, fn ->
        Phoenix.HTML.Form.normalize_value("checkbox", assigns[:value])
      end)

    ~H"""
    <div>
      <label class={["flex items-center ms-2 gap-1.5 text-sm leading-6", @text_color]}>
        <input type="hidden" name={@name} value="false" disabled={@rest[:disabled]} />
        <input
          type="checkbox"
          id={@id}
          name={@name}
          value="true"
          checked={@checked}
          class={["rounded border-primary text-eye focus:ring-0", @bg_color, @custom_classes]}
          {@rest}
        /> {@label}
      </label>

      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "select"} = assigns) do
    ~H"""
    <div>
      <.label for={@id} text_color={@text_color}>{@label}</.label>

      <select
        id={@id}
        name={@name}
        class={[
          "mt-2 block w-full rounded-lg border border-primary bg-primary-lighter text-high-visibility shadow-sm focus:ring-0 sm:text-sm",
          @bg_color,
          @text_color
        ]}
        multiple={@multiple}
        {@rest}
      >
        <%!-- The browser marks the prompt itself. Without the same mark here, LiveView sees a
        changed select on every update and blurs it, closing an open dropdown. --%>
        <option :if={@prompt} value="" selected={@value in [nil, ""]}>{@prompt}</option>
        {Phoenix.HTML.Form.options_for_select(@options, @value)}
      </select>

      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "textarea"} = assigns) do
    ~H"""
    <div>
      <.label for={@id}>{@label}</.label>
      <textarea
        id={@id}
        name={@name}
        class={[
          "mt-2 block min-h-[6rem] w-full rounded-lg border shadow-sm focus:ring-0 sm:text-sm sm:leading-6",
          @errors == [] && "border-primary",
          @errors != [] && "border-red-500",
          @bg_color,
          @text_color,
          @custom_classes
        ]}
        {@rest}
      ><%= Phoenix.HTML.Form.normalize_value("textarea", @value) %></textarea>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  # All other inputs text, datetime-local, url, password, etc. are handled here...
  def input(assigns) do
    ~H"""
    <div>
      <.label for={@id} text_color={@text_color}>{@label}</.label>

      <input
        type={@type}
        name={@name}
        id={@id}
        value={Phoenix.HTML.Form.normalize_value(@type, @value)}
        class={[
          "mt-1.5 block w-full rounded-lg border shadow-sm focus:ring-0 sm:text-sm sm:leading-6",
          @errors == [] && "border-primary",
          @errors != [] && "border-red-500",
          @bg_color,
          @text_color,
          @custom_classes
        ]}
        {@rest}
      />
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  @doc """
  Renders a label.
  """
  attr :for, :string, default: nil
  attr :text_color, :string, default: ""
  slot :inner_block, required: true

  def label(assigns) do
    ~H"""
    <label for={@for} class={["block text-sm font-semibold leading-6 text-high-visibility", @text_color]}>
      {render_slot(@inner_block)}
    </label>
    """
  end

  @doc """
  Generates a generic error message.
  """
  slot :inner_block, required: true

  def error(assigns) do
    ~H"""
    <p class="mt-2 flex gap-2 text-sm leading-6 text-error-two">
      <.icon name="hero-exclamation-circle-mini" class="mt-0.5 h-5 w-5 flex-none" /> {render_slot(@inner_block)}
    </p>
    """
  end

  @doc """
  Renders a header with title.
  """
  attr :class, :string, default: nil

  slot :inner_block, required: true
  slot :subtitle
  slot :actions

  def header(assigns) do
    ~H"""
    <header class={[@actions != [] && "flex items-center justify-between gap-6", @class]}>
      <div>
        <h1 class="text-lg font-semibold leading-8 text-high-visibility">
          {render_slot(@inner_block)}
        </h1>

        <p :if={@subtitle != []} class="mt-2 text-sm leading-6 text-low-visibility">
          {render_slot(@subtitle)}
        </p>
      </div>

      <div class="flex-none">{render_slot(@actions)}</div>
    </header>
    """
  end

  @doc ~S"""
  Renders a table with generic styling.

  ## Examples

      <.table id="users" rows={@users}>
        <:col :let={user} label="id"><%= user.id %></:col>
        <:col :let={user} label="username"><%= user.username %></:col>
      </.table>
  """
  attr :id, :string, required: true
  attr :rows, :list, required: true
  attr :row_id, :any, default: nil, doc: "the function for generating the row id"
  attr :row_click, :any, default: nil, doc: "the function for handling phx-click on each row"

  attr :row_item, :any,
    default: &Function.identity/1,
    doc: "the function for mapping each row before calling the :col and :action slots"

  slot :col, required: true do
    attr :label, :string
  end

  slot :action, doc: "the slot for showing user actions in the last table column"

  def table(assigns) do
    assigns =
      with %{rows: %Phoenix.LiveView.LiveStream{}} <- assigns do
        assign(assigns, row_id: assigns.row_id || fn {id, _item} -> id end)
      end

    ~H"""
    <div class="overflow-y-auto px-4 sm:overflow-visible sm:px-0">
      <table class="w-[40rem] mt-11 sm:w-full">
        <thead class="text-left text-sm leading-6 text-low-visibility">
          <tr>
            <th :for={col <- @col} class="p-0 pb-4 pr-6 font-normal">{col[:label]}</th>

            <th :if={@action != []} class="relative p-0 pb-4">
              <span class="sr-only">{gettext("Actions")}</span>
            </th>
          </tr>
        </thead>

        <tbody
          id={@id}
          phx-update={match?(%Phoenix.LiveView.LiveStream{}, @rows) && "stream"}
          class="relative divide-y divide-primary border-t border-primary text-sm leading-6 text-mid-visibility"
        >
          <tr :for={row <- @rows} id={@row_id && @row_id.(row)} class="group bg-hover">
            <td
              :for={{col, i} <- Enum.with_index(@col)}
              phx-click={@row_click && @row_click.(row)}
              class={["relative p-0", @row_click && "hover:cursor-pointer"]}
            >
              <div class="block py-4 pr-6">
                <span class="absolute -inset-y-px right-0 -left-4 group-hover:bg-[var(--surface-hover)] sm:rounded-l-xl" />
                <span class={["relative", i == 0 && "font-semibold text-high-visibility"]}>
                  {render_slot(col, @row_item.(row))}
                </span>
              </div>
            </td>

            <td :if={@action != []} class="relative w-14 p-0">
              <div class="relative whitespace-nowrap py-4 text-right text-sm font-medium">
                <span class="absolute -inset-y-px -right-4 left-0 group-hover:bg-[var(--surface-hover)] sm:rounded-r-xl" />
                <span :for={action <- @action} class="relative ml-4 font-semibold leading-6 text-eye text-hover-high-visibility">
                  {render_slot(action, @row_item.(row))}
                </span>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  @doc """
  Renders a data list.

  ## Examples

      <.list>
        <:item title="Title"><%= @post.title %></:item>
        <:item title="Views"><%= @post.views %></:item>
      </.list>
  """
  slot :item, required: true do
    attr :title, :string, required: true
  end

  def list(assigns) do
    ~H"""
    <div class="mt-14">
      <dl class="-my-4 divide-y divide-primary">
        <div :for={item <- @item} class="flex gap-4 py-4 text-sm leading-6 sm:gap-8">
          <dt class="w-1/4 flex-none text-low-visibility">{item.title}</dt>

          <dd class="text-mid-visibility">{render_slot(item)}</dd>
        </div>
      </dl>
    </div>
    """
  end

  @doc """
  Renders a back navigation link.

  ## Examples

      <.back navigate={~p"/posts"}>Back to posts</.back>
  """
  attr :navigate, :any, required: true
  slot :inner_block, required: true

  def back(assigns) do
    ~H"""
    <div class="mt-16">
      <.link navigate={@navigate} class="text-sm font-semibold leading-6 text-eye text-hover-high-visibility">
        <.icon name="hero-arrow-left-solid" class="h-3 w-3" /> {render_slot(@inner_block)}
      </.link>
    </div>
    """
  end

  @doc """
  Renders a [Heroicon](https://heroicons.com).

  Heroicons come in three styles – outline, solid, and mini.
  By default, the outline style is used, but solid and mini may
  be applied by using the `-solid` and `-mini` suffix.

  You can customize the size and colors of the icons by setting
  width, height, and background color classes.

  Icons are extracted from the `deps/heroicons` directory and bundled within
  your compiled app.css by the plugin in your `assets/tailwind.config.js`.

  ## Examples

      <.icon name="hero-x-mark-solid" />
      <.icon name="hero-arrow-path" class="ml-1 w-3 h-3 animate-spin" />
  """
  attr :name, :string, required: true
  attr :class, :any, default: nil

  def icon(%{name: "hero-" <> _} = assigns) do
    ~H"""
    <span class={[@name, @class]} />
    """
  end

  ## JS Commands

  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      time: 150,
      transition:
        {"transition-all transform ease-out duration-300", "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
  end

  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: 150,
      transition:
        {"transition-all transform ease-in duration-200", "opacity-100 translate-y-0 sm:scale-100",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95"}
    )
  end

  def show_modal(js \\ %JS{}, id) when is_binary(id) do
    js
    |> JS.show(to: "##{id}")
    |> JS.show(
      to: "##{id}-bg",
      time: 150,
      transition: {"transition-all transform ease-out duration-300", "opacity-0", "opacity-100"}
    )
    |> show("##{id}-container")
    |> JS.add_class("overflow-hidden", to: "body")
    # Focus is only applied once, so the marked field goes first and wins.
    |> JS.focus_first(to: "##{id}-content [data-modal-focus]")
    |> JS.focus(to: "##{id}-content")
  end

  @doc """
   Helper to show a modal lazily rendered.
  """
  def show_lazy_modal(js \\ %JS{}, id) do
    js
    |> JS.push("show_lazy_modal", value: %{"modal_id" => id})
    |> show_modal(id)
  end

  def hide_modal(js \\ %JS{}, id) do
    js
    |> JS.hide(
      to: "##{id}-bg",
      transition: {"transition-all transform ease-in duration-200", "opacity-100", "opacity-0"}
    )
    |> hide("##{id}-container")
    |> JS.hide(to: "##{id}", transition: {"block", "block", "hidden"})
    |> JS.remove_class("overflow-hidden", to: "body")
    |> JS.pop_focus()
  end

  @doc """
  Translates an error message using gettext.
  """
  def translate_error({msg, opts}) do
    # When using gettext, we typically pass the strings we want
    # to translate as a static argument:
    #
    #     # Translate the number of files with plural rules
    #     dngettext("errors", "1 file", "%{count} files", count)
    #
    # However the error messages in our forms and APIs are generated
    # dynamically, so we need to translate them by calling Gettext
    # with our gettext backend as first argument. Translations are
    # available in the errors.po file (as we use the "errors" domain).
    if count = opts[:count] do
      Gettext.dngettext(ExdockWeb.Gettext, "errors", msg, msg, count, opts)
    else
      Gettext.dgettext(ExdockWeb.Gettext, "errors", msg, opts)
    end
  end

  @doc """
  Translates the errors for a field from a keyword list of errors.
  """
  def translate_errors(errors, field) when is_list(errors) do
    for {^field, {msg, opts}} <- errors, do: translate_error({msg, opts})
  end
end
