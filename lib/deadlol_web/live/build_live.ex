defmodule DeadlolWeb.BuildLive do
  @moduledoc """
  Shows a Deadlock build translated to League of Legends items.

  The translation is loaded with `assign_async/3` once the socket is connected,
  so a skeleton is rendered first.
  """
  use DeadlolWeb, :live_view

  alias Deadlol.Catalog.Tags

  @impl true
  def mount(%{"build_id" => build_id} = params, _session, socket) do
    hero_id = blank_to_nil(params["hero_id"])

    {:ok,
     socket
     |> assign(
       page_title: "Build #{build_id}",
       build_id: build_id,
       hero_id: hero_id,
       share_url: share_url(build_id, hero_id)
     )
     |> load_build()}
  end

  @impl true
  def handle_event("retry", _params, socket) do
    {:noreply, load_build(socket)}
  end

  defp load_build(socket) do
    %{build_id: build_id, hero_id: hero_id} = socket.assigns

    assign_async(socket, :build, fn ->
      with {:ok, build_id} <- parse_id(build_id),
           {:ok, hero_id} <- parse_optional_id(hero_id),
           {:ok, result} <- Deadlol.Translator.translate(build_id, hero_id) do
        {:ok, %{build: result}}
      end
    end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} wide>
      <div class="flex flex-wrap items-center justify-between gap-2">
        <.link navigate={~p"/"} class="btn btn-ghost btn-sm" id="back-link">
          <.icon name="hero-arrow-left" class="size-4" /> Traduzir outra build
        </.link>
        <p class="text-xs text-base-content/60">
          Compartilhe esta tradução:
          <code id="share-url" class="select-all rounded bg-base-200 px-1 py-0.5">{@share_url}</code>
        </p>
      </div>

      <.async_result :let={build} assign={@build}>
        <:loading>
          <.skeleton />
        </:loading>
        <:failed :let={failure}>
          <.error_state reason={failure_reason(failure)} build_id={@build_id} hero_id={@hero_id} />
        </:failed>

        <.build_header header={build.header} summary={build.summary} />

        <p :if={build.sections == []} class="text-base-content/70">
          Nenhum item desta build foi reconhecido no catálogo.
        </p>

        <section
          :for={{section, idx, matched, unmatched} <- sections_with_split(build.sections)}
          id={"section-#{idx}"}
          class="space-y-3 pt-4"
        >
          <div class="flex flex-wrap items-center gap-2">
            <h2 class="text-xl font-semibold">{section.name || "Sem nome"}</h2>
            <span :if={section.optional} class="badge badge-ghost badge-sm">opcional</span>
            <span class="text-sm text-base-content/60">
              {length(matched)} de {length(section.rows)} com equivalente
            </span>
          </div>
          <p :if={present?(section.description)} class="text-sm text-base-content/70">
            {section.description}
          </p>
          <div class="space-y-3">
            <.item_row :for={{row, ridx} <- matched} id={"row-#{idx}-#{ridx}"} row={row} />
          </div>
          <p :if={matched == []} class="text-sm text-base-content/60">
            Nenhum item desta seção tem equivalente no LoL.
          </p>
          <details
            :if={unmatched != []}
            id={"unmatched-#{idx}"}
            class="group/unmatched rounded-box border border-base-300 bg-base-200/40"
          >
            <summary class="flex cursor-pointer list-none items-center gap-2 p-3 text-sm text-base-content/70 select-none">
              <.icon
                name="hero-chevron-right"
                class="size-4 transition-transform group-open/unmatched:rotate-90"
              />
              {length(unmatched)} {if length(unmatched) == 1,
                do: "item sem equivalente",
                else: "itens sem equivalente"}
            </summary>
            <div class="space-y-3 px-3 pb-3">
              <.item_row :for={{row, ridx} <- unmatched} id={"row-#{idx}-#{ridx}"} row={row} />
            </div>
          </details>
        </section>
      </.async_result>
    </Layouts.app>
    """
  end

  ## Components

  defp skeleton(assigns) do
    ~H"""
    <div id="build-loading" class="space-y-4" aria-busy="true">
      <span class="sr-only">Carregando build...</span>
      <div class="flex items-center gap-4">
        <div class="skeleton size-16 shrink-0 rounded-full"></div>
        <div class="flex-1 space-y-2">
          <div class="skeleton h-6 w-1/2"></div>
          <div class="skeleton h-4 w-1/3"></div>
        </div>
      </div>
      <div class="skeleton h-5 w-48"></div>
      <div :for={_ <- 1..4} class="grid grid-cols-1 gap-3 md:grid-cols-2">
        <div class="skeleton h-20"></div>
        <div class="skeleton h-20"></div>
      </div>
    </div>
    """
  end

  attr :reason, :any, required: true
  attr :build_id, :string, required: true
  attr :hero_id, :string, default: nil

  defp error_state(%{reason: :not_found} = assigns) do
    ~H"""
    <div id="build-error" class="alert alert-warning flex-col items-start" role="alert">
      <h2 class="text-lg font-semibold">Build não encontrada</h2>
      <p>Não achamos a build {@build_id}. Confira o ID.</p>
      <p :if={is_nil(@hero_id)} class="text-sm">
        Algumas builds só são encontradas informando também o herói. Tente adicionar
        <code>?hero_id=</code>
        à URL (ex.: <.link
          navigate={~p"/builds/#{@build_id}?#{[hero_id: 7]}"}
          class="link"
        >/builds/{@build_id}?hero_id=7</.link>) ou preencha o ID do herói na <.link
          navigate={~p"/"}
          class="link"
        >página inicial</.link>.
      </p>
    </div>
    """
  end

  defp error_state(%{reason: :rate_limited} = assigns) do
    ~H"""
    <div id="build-error" class="alert alert-warning flex-col items-start" role="alert">
      <h2 class="text-lg font-semibold">Muitas requisições, tente em instantes</h2>
      <p>A API do Deadlock limitou nossas consultas por um momento.</p>
      <button type="button" phx-click="retry" class="btn btn-sm" id="retry-button">
        <.icon name="hero-arrow-path" class="size-4" /> Tentar novamente
      </button>
    </div>
    """
  end

  defp error_state(%{reason: :invalid_id} = assigns) do
    ~H"""
    <div id="build-error" class="alert alert-error flex-col items-start" role="alert">
      <h2 class="text-lg font-semibold">ID inválido</h2>
      <p>O ID da build e o ID do herói devem ser números inteiros positivos.</p>
      <.link navigate={~p"/"} class="btn btn-sm">Voltar ao início</.link>
    </div>
    """
  end

  defp error_state(assigns) do
    ~H"""
    <div id="build-error" class="alert alert-error flex-col items-start" role="alert">
      <h2 class="text-lg font-semibold">Não foi possível carregar a build</h2>
      <p>{generic_error_message(@reason)}</p>
      <button type="button" phx-click="retry" class="btn btn-sm" id="retry-button">
        <.icon name="hero-arrow-path" class="size-4" /> Tentar novamente
      </button>
    </div>
    """
  end

  attr :header, :map, required: true
  attr :summary, :map, required: true

  defp build_header(assigns) do
    ~H"""
    <header id="build-header" class="flex flex-col gap-4 sm:flex-row sm:items-center">
      <img
        :if={@header.hero && @header.hero.image_url}
        src={@header.hero.image_url}
        alt={@header.hero.name}
        class="size-16 shrink-0 rounded-full bg-base-300 object-cover"
      />
      <div class="min-w-0 flex-1 space-y-1">
        <h1 class="break-words text-2xl font-bold">{@header.name || "Build sem nome"}</h1>
        <p class="flex flex-wrap gap-x-3 gap-y-1 text-sm text-base-content/70">
          <span :if={@header.hero}>Herói: <strong>{@header.hero.name}</strong></span>
          <span>Build #{@header.build_id}</span>
          <span :if={@header.version}>Versão {@header.version}</span>
          <span :if={@header.author_account_id}>Autor: conta {@header.author_account_id}</span>
          <span :if={@header.updated_at}>Atualizada em {format_date(@header.updated_at)}</span>
        </p>
      </div>
    </header>
    <p
      :if={present?(@header.description)}
      class="whitespace-pre-line text-sm text-base-content/70"
    >
      {@header.description}
    </p>
    <div id="build-summary" class="stats border border-base-300 bg-base-200">
      <div class="stat py-3">
        <div class="stat-value text-2xl">
          {@summary.matched} de {@summary.total} itens com equivalente
        </div>
        <div class="stat-desc">
          Equivalências com confiança baixa aparecem como “Sem equivalente”.
        </div>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :row, :map, required: true

  defp item_row(assigns) do
    ~H"""
    <article id={@id} class="rounded-box border border-base-300 bg-base-100 p-3">
      <div class="grid grid-cols-1 items-stretch gap-3 md:grid-cols-[1fr_auto_1fr]">
        <div
          tabindex="0"
          class={[
            "group/tip relative flex items-center gap-3 rounded-box border-l-4 p-2 outline-none focus-visible:ring-2 focus-visible:ring-primary",
            slot_classes(@row.deadlock_item.slot)
          ]}
        >
          <.item_tooltip
            id={"#{@id}-dl-tip"}
            name={@row.deadlock_item.name}
            tooltip={@row.deadlock_item.tooltip}
            fallback={@row.deadlock_item.description}
          />
          <img
            :if={@row.deadlock_item.image_url}
            src={@row.deadlock_item.image_url}
            alt=""
            class="size-12 shrink-0 rounded bg-base-300 object-contain"
            loading="lazy"
          />
          <div class="min-w-0">
            <p class="font-semibold">{@row.deadlock_item.name}</p>
            <p class="text-xs text-base-content/70">
              {slot_label(@row.deadlock_item.slot)}
              <span :if={@row.deadlock_item.tier}>· Tier {@row.deadlock_item.tier}</span>
              <span :if={@row.deadlock_item.cost}>· {format_number(@row.deadlock_item.cost)} almas</span>
            </p>
          </div>
        </div>

        <div class="hidden items-center justify-center md:flex" aria-hidden="true">
          <.icon name="hero-arrow-right" class="size-5 text-base-content/40" />
        </div>

        <div
          :if={@row.lol_item}
          tabindex="0"
          class="lol-item group/tip relative flex items-center gap-3 rounded-box border-l-4 border-info bg-info/10 p-2 outline-none focus-visible:ring-2 focus-visible:ring-primary"
        >
          <.item_tooltip
            id={"#{@id}-lol-tip"}
            name={@row.lol_item.name}
            tooltip={@row.lol_item.tooltip}
            fallback={@row.lol_item.description}
          />
          <img
            :if={@row.lol_item.image_url}
            src={@row.lol_item.image_url}
            alt=""
            class="size-12 shrink-0 rounded bg-base-300 object-contain"
            loading="lazy"
          />
          <div class="min-w-0">
            <p class="font-semibold">{@row.lol_item.name}</p>
            <p
              :if={@row.lol_item.kind == "summoner_spell"}
              class="summoner-spell text-xs text-base-content/70"
            >
              <span class="badge badge-xs badge-accent">Feitiço de invocador</span>
              <span :if={@row.lol_item.tooltip && @row.lol_item.tooltip["cooldown"]}>
                · recarga {@row.lol_item.tooltip["cooldown"]}
              </span>
            </p>
            <p
              :if={@row.lol_item.kind != "summoner_spell" and @row.lol_item.gold_total}
              class="text-xs text-base-content/70"
            >
              {format_number(@row.lol_item.gold_total)} de ouro
            </p>
          </div>
        </div>

        <div
          :if={is_nil(@row.lol_item)}
          class="no-equivalent flex flex-col justify-center rounded-box border border-dashed border-base-300 bg-base-200/60 p-2 text-sm text-base-content/60"
        >
          <p class="font-medium">Sem equivalente</p>
          <p :if={present?(@row.reason)} class="text-xs">{@row.reason}</p>
          <p :if={!present?(@row.reason) and is_nil(@row.confidence)} class="text-xs">
            Este item ainda não foi mapeado.
          </p>
          <p :if={@row.candidate_lol_item} class="text-xs">
            Candidato com baixa confiança: {@row.candidate_lol_item.name}
          </p>
        </div>
      </div>

      <div
        :if={@row.tags != [] or show_confidence?(@row)}
        class="mt-2 flex flex-wrap items-center gap-2"
      >
        <span
          :for={tag <- @row.tags}
          class="badge badge-sm border-0 text-white"
          style={"background-color: #{Tags.color(tag) || "#64748b"}"}
        >
          {Tags.label(tag) || tag}
        </span>
        <span
          :if={show_confidence?(@row)}
          class="badge badge-sm badge-outline tooltip tooltip-top"
          data-tip={@row.reason}
          title={@row.reason}
        >
          Confiança {format_percent(@row.confidence)}
        </span>
      </div>

      <p :if={present?(@row.annotation)} class="mt-2 text-xs italic text-base-content/70">
        Nota do autor: {@row.annotation}
      </p>
    </article>
    """
  end

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :tooltip, :map, default: nil
  attr :fallback, :string, default: nil

  # Pure CSS popover (hover or keyboard focus on the card). Data comes from the local
  # `tooltip` column, so no request is made to any third-party API.
  defp item_tooltip(assigns) do
    assigns = assign(assigns, :sections, tooltip_sections(assigns.tooltip))

    ~H"""
    <div
      :if={@sections != [] or present?(@fallback)}
      id={@id}
      role="tooltip"
      class="item-tooltip pointer-events-none invisible absolute top-full left-0 z-30 mt-2 w-80 max-w-[90vw] rounded-box border border-base-300 bg-base-100 p-3 text-sm opacity-0 shadow-xl transition-opacity group-hover/tip:visible group-hover/tip:opacity-100 group-focus/tip:visible group-focus/tip:opacity-100"
    >
      <div class="mb-2 flex items-baseline justify-between gap-2">
        <p class="font-semibold">{@name}</p>
        <span :if={@tooltip && @tooltip["cooldown"]} class="shrink-0 text-xs text-base-content/60">
          <.icon name="hero-clock" class="size-3" /> {@tooltip["cooldown"]}
        </span>
      </div>
      <div
        :for={section <- @sections}
        class="border-t border-base-300 py-2 first:border-t-0 first:pt-0"
      >
        <p
          :if={section_heading(section)}
          class="mb-1 text-xs font-semibold uppercase tracking-wide text-base-content/60"
        >
          {section_heading(section)}
        </p>
        <ul :if={section["stats"] != []} class="mb-1 space-y-0.5">
          <li :for={stat <- section["stats"]} class="flex justify-between gap-3">
            <span class="text-base-content/80">{stat["label"]}</span>
            <span class="font-mono font-medium">{stat["value"]}</span>
          </li>
        </ul>
        <p :if={section["text"]} class="whitespace-pre-line text-base-content/80">
          {section["text"]}
        </p>
      </div>
      <p :if={@sections == []} class="whitespace-pre-line text-base-content/80">{@fallback}</p>
    </div>
    """
  end

  defp tooltip_sections(%{"sections" => sections}) when is_list(sections), do: sections
  defp tooltip_sections(_), do: []

  defp section_heading(%{"kind" => "active", "title" => title}),
    do: if(title, do: "Ativo · #{title}", else: "Ativo")

  defp section_heading(%{"kind" => "passive", "title" => title}),
    do: if(title, do: "Passivo · #{title}", else: "Passivo")

  defp section_heading(_), do: nil

  ## Helpers

  # Rows keep their original index (stable DOM ids); matched ones are shown, the rest collapsed.
  defp sections_with_split(sections) do
    for {section, idx} <- Enum.with_index(sections) do
      {matched, unmatched} = split_rows(section.rows)
      {section, idx, matched, unmatched}
    end
  end

  defp split_rows(rows) do
    rows
    |> Enum.with_index()
    |> Enum.split_with(fn {row, _idx} -> row.lol_item != nil end)
  end

  # Confidence only means something when a LoL candidate was mapped.
  defp show_confidence?(row), do: is_number(row.confidence) and row.candidate_lol_item != nil

  defp slot_classes("weapon"), do: "border-amber-500 bg-amber-500/10"
  defp slot_classes("vitality"), do: "border-green-500 bg-green-500/10"
  defp slot_classes("spirit"), do: "border-purple-500 bg-purple-500/10"
  defp slot_classes(_), do: "border-base-300 bg-base-200"

  defp slot_label("weapon"), do: "Arma"
  defp slot_label("vitality"), do: "Vitalidade"
  defp slot_label("spirit"), do: "Espírito"
  defp slot_label(_), do: "Item"

  defp failure_reason({:error, reason}), do: reason
  defp failure_reason({:exit, _reason}), do: :crash
  defp failure_reason(other), do: other

  defp generic_error_message(:timeout), do: "A API do Deadlock demorou demais para responder."

  defp generic_error_message(:server_error),
    do: "A API do Deadlock está com problemas no momento."

  defp generic_error_message(_), do: "Ocorreu um erro inesperado. Tente novamente em instantes."

  defp parse_id(value) when is_integer(value) and value > 0, do: {:ok, value}

  defp parse_id(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} when int > 0 -> {:ok, int}
      _ -> {:error, :invalid_id}
    end
  end

  defp parse_id(_), do: {:error, :invalid_id}

  defp parse_optional_id(nil), do: {:ok, nil}
  defp parse_optional_id(value), do: parse_id(value)

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(_), do: nil

  defp share_url(build_id, nil), do: url(~p"/builds/#{build_id}")
  defp share_url(build_id, hero_id), do: url(~p"/builds/#{build_id}?#{[hero_id: hero_id]}")

  defp present?(value), do: is_binary(value) and String.trim(value) != ""

  defp format_date(%DateTime{} = dt), do: Calendar.strftime(dt, "%d/%m/%Y")
  defp format_date(_), do: nil

  defp format_percent(value) when is_number(value), do: "#{round(value * 100)}%"

  defp format_number(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1.")
    |> String.reverse()
  end

  defp format_number(n), do: to_string(n)
end
