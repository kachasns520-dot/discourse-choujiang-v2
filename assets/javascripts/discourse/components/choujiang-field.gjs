const ChoujiangField = <template>
  <div
    class="choujiang-field {{if @wide 'choujiang-field--wide'}} {{if @class @class}}"
  >
    {{#if @label}}
      <label class="choujiang-field__label">{{@label}}</label>
    {{/if}}

    <div class="choujiang-field__control">
      {{yield}}
    </div>

    {{#if @validation}}
      <div class="choujiang-field__validation">
        {{@validation}}
      </div>
    {{else if @error}}
      <div class="choujiang-field__validation">
        {{@error}}
      </div>
    {{/if}}
  </div>
</template>;

export default ChoujiangField;
